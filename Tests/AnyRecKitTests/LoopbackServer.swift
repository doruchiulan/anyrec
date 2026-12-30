import Foundation
import Network

/// A web server on 127.0.0.1 that can cut a reply short, which `URLProtocol` cannot do in a
/// way that leaves URLSession anything to resume.
final class LoopbackServer: @unchecked Sendable {
    struct Request {
        let number: Int
        let path: String
        let offset: Int
    }

    struct Reply {
        var status: Int
        var headers: [String: String] = [:]
        var body = Data()
        var cutAfter: Int?

        /// What a host that supports ranges answers.
        static func ranged(_ file: Data, _ request: Request, tag: String = "one", cutAfter: Int? = nil) -> Reply {
            var headers = ["Accept-Ranges": "bytes", "ETag": "\"\(tag)\""]
            if request.offset > 0 {
                headers["Content-Range"] = "bytes \(request.offset)-\(file.count - 1)/\(file.count)"
            }
            return Reply(
                status: request.offset > 0 ? 206 : 200, headers: headers,
                body: file.dropFirst(request.offset), cutAfter: cutAfter)
        }
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "anyrec.test.loopback")
    private let answer: (Request) -> Reply
    private var requests: [Request] = []

    /// Where each request asked to start, 0 for the whole file.
    var offsets: [Int] { queue.sync { requests.map(\.offset) } }

    init(answer: @escaping (Request) -> Reply) async throws {
        self.answer = answer
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            connection.start(queue: self.queue)
            self.read(connection, Data())
        }
        let (ready, isReady) = AsyncStream.makeStream(of: Void.self)
        listener.stateUpdateHandler = { if case .ready = $0 { isReady.yield() } }
        listener.start(queue: queue)
        for await _ in ready { break }
    }

    deinit { listener.cancel() }

    func url(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)\(path)")! }

    private func read(_ connection: NWConnection, _ earlier: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, ended, error in
            let head = earlier + (data ?? Data())
            if head.range(of: Data("\r\n\r\n".utf8)) != nil {
                self.respond(connection, String(decoding: head, as: UTF8.self))
            } else if !ended, error == nil {
                self.read(connection, head)
            }
        }
    }

    private func respond(_ connection: NWConnection, _ head: String) {
        let offset = head.firstMatch(of: #/(?i)\r\nrange: bytes=(\d+)-/#).flatMap { Int($0.1) } ?? 0
        let request = Request(
            number: requests.count + 1, path: String(head.split(separator: " ")[1]), offset: offset)
        requests.append(request)
        let reply = answer(request)
        var lines = ["HTTP/1.1 \(reply.status) Reply", "Content-Length: \(reply.body.count)", "Connection: close"]
        lines += reply.headers.map { "\($0): \($1)" }
        let sent = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + reply.body.prefix(reply.cutAfter ?? .max)
        connection.send(
            content: sent,
            completion: .contentProcessed { [queue] _ in
                /// Closing at once can throw away bytes the client has not read yet.
                queue.asyncAfter(deadline: .now() + 0.1) { connection.cancel() }
            })
    }
}
