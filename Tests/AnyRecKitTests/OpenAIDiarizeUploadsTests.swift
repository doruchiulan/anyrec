import Foundation
import Testing
@testable import AnyRecKit

/// Answers every request to the transcription endpoint with one segment by speaker "A",
/// as the diarising model letters each request from "A" on its own. Nothing leaves the
/// machine.
final class DiarizeStub: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var served = 0
    static var requests: Int { lock.withLock { served } }
    static func reset() { lock.withLock { served = 0 } }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "api.openai.com" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let number = Self.lock.withLock { () -> Int in Self.served += 1; return Self.served }
        let body = #"{"language":"english","segments":[{"start":1,"end":5,"text":"Request \#(number)","speaker":"A"}]}"#
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// "Speaker letters are only consistent within a single request" (OpenAITranscriber.Model).
/// A call whose speech spans more than an hour is still cut into several uploads, and the
/// letters that come back are used as if they were one set.
@Suite("OpenAI diarized transcript of a call longer than one upload",
       .enabled(if: Muxer.ffmpegPath() != nil), .serialized)
struct OpenAIDiarizeUploadsTests {
    @Test("Speaker A of the second upload is not taken for speaker A of the first")
    func lettersAcrossUploads() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("anyrec-openai-test-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let call = directory.appendingPathComponent("call.m4a")
        let made = try Shell.run(try #require(Muxer.ffmpegPath()), [
            "-nostdin", "-y", "-v", "error", "-f", "lavfi", "-i", "anullsrc=r=16000:cl=mono",
            "-t", "3700", "-c:a", "aac", "-b:a", "16k", call.path,
        ])
        try #require(made.succeeded)

        URLProtocol.registerClass(DiarizeStub.self)
        defer { URLProtocol.unregisterClass(DiarizeStub.self) }
        // A request with no audio first: the stub must answer it before any audio is sent.
        DiarizeStub.reset()
        _ = try? await URLSession.shared.data(from: OpenAITranscriber.endpoint)
        try #require(DiarizeStub.requests == 1, "the stub did not intercept; nothing may be uploaded")
        DiarizeStub.reset()
        let speech = try await OpenAITranscriber(key: "not-a-key", model: .diarize)
            .speech(of: call, in: [10..<3_700], language: nil)

        #expect(DiarizeStub.requests == 2, "3,690 s of call goes up as two requests")
        let first = try #require(speech.utterances.first { $0.text == "Request 1" })
        let second = try #require(speech.utterances.first { $0.text == "Request 2" })
        #expect(second.start > 3_600, "the second request's line is placed in the second hour")
        #expect(first.speaker != second.speaker,
                "both lines carry \(first.speaker): two requests lettered separately are shown as one voice")
    }
}
