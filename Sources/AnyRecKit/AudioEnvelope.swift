import Foundation

/// Loudness over time: the shape of who-is-talking-when, which is what survives
/// a room when a waveform does not. Bleed detection compares two of these, speech
/// detection looks for where one rises, and attribution asks which of two is
/// louder while a line is being said.
public struct AudioEnvelope: Sendable, Equatable {
    static let sampleRate = 8_000
    static let frame = 160
    static let frameDuration = Double(frame) / Double(sampleRate)

    public let frames: [Double]

    public init(frames: [Double]) { self.frames = frames }

    public var isEmpty: Bool { frames.isEmpty }
    public var peak: Double { frames.max() ?? 0 }
    public var duration: TimeInterval { Self.time(of: frames.count) }

    /// The quiet a track never goes below — room tone, preamp hiss, a fan. Read as
    /// a low percentile so a pause of any length cannot drag it up.
    public var noiseFloor: Double {
        guard !frames.isEmpty else { return 0 }
        return frames.sorted()[frames.count / 5]
    }

    static func time(of index: Int) -> TimeInterval { Double(index) * frameDuration }
    static func index(at time: TimeInterval) -> Int { Int(time / frameDuration) }

    /// Mean loudness over a span. Zero when the span falls outside the recording.
    public func level(from start: TimeInterval, to end: TimeInterval) -> Double {
        let first = max(0, Self.index(at: start))
        let last = min(frames.count, Self.index(at: end) + 1)
        guard first < last else { return 0 }
        return frames[first..<last].reduce(0, +) / Double(last - first)
    }

    /// This track as a mix heard it with `key` ducking it: silent for as long as the
    /// key is above `threshold`, and for `release` after it drops below. The rest is
    /// untouched. Frames are in sample units, so a full-scale threshold is scaled
    /// before it gets here.
    public func held(under key: AudioEnvelope, threshold: Double, release: TimeInterval)
        -> AudioEnvelope
    {
        let hold = Self.index(at: release)
        var quietUntil = -1
        let heldFrames = frames.indices.map { index -> Double in
            if index < key.frames.count, key.frames[index] > threshold {
                quietUntil = index + hold
            }
            return index <= quietUntil ? 0 : frames[index]
        }
        return AudioEnvelope(frames: heldFrames)
    }

    /// This track with everything outside `spans` silenced.
    public func only(during spans: [Range<TimeInterval>]) -> AudioEnvelope {
        let ordered = spans.sorted { $0.lowerBound < $1.lowerBound }
        var cursor = 0
        let kept = frames.indices.map { index -> Double in
            let time = Self.time(of: index)
            while cursor < ordered.count, ordered[cursor].upperBound <= time { cursor += 1 }
            return cursor < ordered.count && ordered[cursor].contains(time) ? frames[index] : 0
        }
        return AudioEnvelope(frames: kept)
    }

    /// Decoding is the cost — tens of seconds for an hour-long track — and a pass reads
    /// the same two tracks for bleed, speech and attribution, then again for the next
    /// regeneration. So the last few envelopes are remembered, keyed by path, size and
    /// modification time: a track that changes is decoded again.
    public static func of(_ url: URL, using ffmpeg: String) -> AudioEnvelope? {
        let key = Memo.key(url)
        if let key, let cached = Memo.shared.value(for: key) { return cached }
        guard let envelope = decode(url, using: ffmpeg) else { return nil }
        if let key { Memo.shared.store(envelope, for: key) }
        return envelope
    }

    /// Several tracks decoded side by side, in the order given.
    public static func of(_ urls: [URL], using ffmpeg: String) -> [AudioEnvelope?] {
        var results = [AudioEnvelope?](repeating: nil, count: urls.count)
        results.withUnsafeMutableBufferPointer { slots in
            DispatchQueue.concurrentPerform(iterations: urls.count) { index in
                slots[index] = of(urls[index], using: ffmpeg)
            }
        }
        return results
    }

    private final class Memo: @unchecked Sendable {
        static let shared = Memo()
        static let capacity = 6
        private let lock = NSLock()
        private var entries: [(key: String, envelope: AudioEnvelope)] = []

        static func key(_ url: URL) -> String? {
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = values.fileSize, let modified = values.contentModificationDate else { return nil }
            return "\(url.standardizedFileURL.path)|\(size)|\(modified.timeIntervalSince1970)"
        }

        func value(for key: String) -> AudioEnvelope? {
            lock.withLock { entries.first { $0.key == key }?.envelope }
        }

        func store(_ envelope: AudioEnvelope, for key: String) {
            lock.withLock {
                entries.removeAll { $0.key == key }
                entries.append((key, envelope))
                if entries.count > Self.capacity { entries.removeFirst() }
            }
        }
    }

    struct PCMFrames {
        private var pending = Data()
        private(set) var frames: [Double] = []

        mutating func append(_ bytes: Data) {
            let frameBytes = frame * MemoryLayout<Int16>.size
            pending.append(bytes)
            let complete = pending.count - pending.count % frameBytes
            pending.withUnsafeBytes { raw in
                for start in stride(from: 0, to: complete, by: frameBytes) {
                    var sum = 0.0
                    for offset in stride(from: start, to: start + frameBytes, by: MemoryLayout<Int16>.size) {
                        let value = raw.loadUnaligned(fromByteOffset: offset, as: Int16.self)
                        let sample = Double(Int16(littleEndian: value))
                        sum += sample * sample
                    }
                    frames.append((sum / Double(frame)).squareRoot())
                }
            }
            pending = Data(pending.dropFirst(complete))
        }
    }

    private static func decode(_ url: URL, using ffmpeg: String) -> AudioEnvelope? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = [
            "-nostdin", "-v", "error", "-i", url.path,
            "-ac", "1", "-ar", "\(sampleRate)", "-f", "s16le", "pipe:1",
        ]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }

        let reader = output.fileHandleForReading
        var pcm = PCMFrames()
        do {
            // FileHandle can retain each read until the worker's autorelease pool drains.
            while let chunk = try autoreleasepool(invoking: { try reader.read(upToCount: 64 * 1024) }),
                !chunk.isEmpty
            {
                pcm.append(chunk)
            }
        } catch {
            try? reader.close()
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
            return nil
        }
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { return nil }
        return AudioEnvelope(frames: pcm.frames)
    }
}
