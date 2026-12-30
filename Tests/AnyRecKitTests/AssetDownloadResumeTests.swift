import CryptoKit
import Foundation
import Testing

@testable import AnyRecKit

@Suite("AssetDownload over a connection that drops", .serialized, .timeLimit(.minutes(1)))
struct AssetDownloadResumeTests {
    private let body = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: ($0 &* 31) >> 7) })
    private let cut = 1_000_003

    @Test("continues from the bytes already here, and the count never goes back or past the end")
    func resumes() async throws {
        let server = try await LoopbackServer { [body, cut] request in
            .ranged(body, request, cutAfter: request.number < 3 ? cut : nil)
        }
        let folder = try Folder()
        let seen = Counts()

        let file = try await fetch(from: server, into: folder) { seen.append($0) }

        #expect(try Data(contentsOf: file) == body)
        #expect(server.offsets.count == 3)
        #expect(server.offsets.isClimbing)
        #expect(seen.values == seen.values.sorted())
        #expect(seen.values.last == Int64(body.count))
    }

    @Test("stops after its retries, and the next press continues from there")
    func bounded() async throws {
        let server = try await LoopbackServer { [body] request in
            .ranged(body, request, cutAfter: request.number < 4 ? 500_000 : nil)
        }
        let folder = try Folder()

        await #expect(throws: URLError.self) { try await fetch(from: server, into: folder) }
        #expect(server.offsets.count == 3)
        #expect(try folder.names.isEmpty)

        let file = try await fetch(from: server, into: folder)
        #expect(try Data(contentsOf: file) == body)
        #expect(server.offsets.count == 4)
        #expect(server.offsets.isClimbing)
    }

    enum Obstacle: CaseIterable { case rangeIgnored, rangeRefused, fileChanged, linkExpired }

    @Test("starts again from zero when the server will not continue", arguments: Obstacle.allCases)
    func restarts(_ obstacle: Obstacle) async throws {
        let older = Data(body.reversed())
        let server = try await LoopbackServer { [body, cut] request in
            if obstacle == .linkExpired, request.path == "/model" {
                return .init(status: 302, headers: ["Location": "/signed/\(request.number)"])
            }
            let first = request.number == (obstacle == .linkExpired ? 2 : 1)
            if first {
                return .ranged(obstacle == .fileChanged ? older : body, request, tag: "one", cutAfter: cut)
            }
            guard request.offset > 0 else { return .ranged(body, request) }
            switch obstacle {
            case .rangeIgnored, .fileChanged: return .init(status: 200, headers: ["ETag": "\"two\""], body: body)
            case .rangeRefused: return .init(status: 416)
            case .linkExpired: return .init(status: 403)
            }
        }
        let folder = try Folder()

        let file = try await fetch(from: server, into: folder)

        #expect(try Data(contentsOf: file) == body)
        #expect(server.offsets.contains { $0 > 0 }, "it asked to continue first")
    }

    @Test("a continued file that fails its checksum is dropped, so trying again starts clean")
    func corrupt() async throws {
        let server = try await LoopbackServer { [body, cut] request in
            request.number == 1
                ? .ranged(Data(count: body.count), request, cutAfter: cut) : .ranged(body, request)
        }
        let folder = try Folder()

        await #expect(throws: AssetDownload.Failure.self) { try await fetch(from: server, into: folder) }
        #expect(try folder.names.isEmpty)

        let file = try await fetch(from: server, into: folder)
        #expect(try Data(contentsOf: file) == body)
        #expect(server.offsets.map { $0 > 0 } == [false, true, false])
    }

    @Test("cancelling while it waits to retry stops at once and deletes what had arrived")
    func cancelled() async throws {
        let server = try await LoopbackServer { [body, cut] request in
            .ranged(body, request, cutAfter: request.number == 1 ? cut : nil)
        }
        let folder = try Folder()
        let earlier = partialFiles
        let task = Task { try await fetch(from: server, into: folder, pauses: [.seconds(600)]) }
        while partialFiles.subtracting(earlier).isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(300))

        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(server.offsets == [0])
        while !partialFiles.subtracting(earlier).isEmpty { try await Task.sleep(for: .milliseconds(20)) }

        _ = try await fetch(from: server, into: folder)
        #expect(server.offsets == [0, 0])
    }

    /// URLSession's own partial files. The size leaves out the few bytes other suites fetch.
    private var partialFiles: Set<String> {
        let folder = FileManager.default.temporaryDirectory
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return Set(names.filter { name in
            guard name.hasPrefix("CFNetworkDownload_") else { return false }
            let path = folder.appendingPathComponent(name).path
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size]) as? Int
            return size ?? 0 > 1_000
        })
    }

    @discardableResult
    private func fetch(
        from server: LoopbackServer, into folder: Folder, pauses: [Duration] = [.zero, .zero],
        progress: @escaping @Sendable (Int64) -> Void = { _ in }
    ) async throws -> URL {
        let sha = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        let asset = AssetDownload.Asset(
            name: "model.bin", url: server.url("/model"), sha256: sha, bytes: Int64(body.count))
        return try await AssetDownload.fetch(asset, into: folder.url, pauses: pauses, progress: progress)
    }
}

extension [Int] {
    /// Each request asked for less than the one before it.
    fileprivate var isClimbing: Bool { zip(self, dropFirst()).allSatisfy(<) }
}

private final class Folder: Sendable {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-test-\(UUID().uuidString)")
    var names: [String] { get throws { try FileManager.default.contentsOfDirectory(atPath: url.path) } }
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
}

private final class Counts: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Int64] = []
    var values: [Int64] { lock.withLock { all } }
    func append(_ value: Int64) { lock.withLock { all.append(value) } }
}
