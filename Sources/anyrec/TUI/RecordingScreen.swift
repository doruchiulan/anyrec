import Foundation
import AnyRecKit

/// The live screen: elapsed time, frame count, and a meter per audio track.
struct RecordingScreen {
    let session: RecordingSession

    enum Ending {
        case stopped
        case deadline
    }

    func run() async -> Ending {
        while true {
            if session.captureEnded { return .stopped }
            if session.reachedDeadline { return .deadline }

            Terminal.write(render(elapsed: session.elapsed))
            if Self.stops(Terminal.readKey()) { return .stopped }
            await Task.yield()
        }
    }

    static func stops(_ key: Key?) -> Bool {
        switch key {
        case .character("q"), .escape, .interrupt: true
        default: false
        }
    }

    private func render(elapsed: TimeInterval) -> String {
        let width = max(20, min(40, Terminal.size().columns - 40))
        let progress = session.progress()
        let target = session.target

        var lines = [
            "",
            "  " + styled("● REC", .bold, .red) + "  " + clock(elapsed) + remaining(elapsed),
            "",
            "  " + styled(clip(target.describing, to: 60), .bold),
            "  "
                + styled(
                    session.configuration.video
                        ? "\(target.width)×\(target.height) · \(session.configuration.fps) fps · \(progress.screenFrames) frames"
                        : "Audio only — no video is being saved",
                    .dim),
            "",
        ]

        lines += tracks.map { "  " + meter($0, width: width) }
        lines += [
            "",
            "  "
                + styled(
                    clip(session.plan.directory.path, to: Terminal.size().columns - 4), .dim),
        ]

        if session.configuration.video,
            DropRate.worthReporting(progress.droppedSamples, of: progress.screenFrames)
        {
            lines.append(
                "  " + styled("\(progress.droppedSamples) buffers dropped — try --fps 24", .yellow)
            )
        }
        lines += ["", "  " + styled("q or Ctrl-C to stop", .dim)]

        return Terminal.home + lines.map { $0 + Terminal.clearLine }.joined(separator: "\r\n")
            + "\r\n" + Terminal.clearToEnd
    }

    private var tracks: [AudioTrack] {
        let configuration = session.configuration
        return AudioTrack.allCases.filter {
            $0 == .systemAudio ? configuration.systemAudio : configuration.microphone != nil
        }
    }

    private func meter(_ track: AudioTrack, width: Int) -> String {
        Meter.render(
            track.rawValue,
            level: session.levels.level(for: track),
            sessionPeak: session.levels.sessionPeak(for: track),
            width: width
        )
    }

    private func clock(_ elapsed: TimeInterval) -> String {
        let total = Int(elapsed)
        return String(format: "%02d:%02d:%02d", total / 3_600, (total / 60) % 60, total % 60)
    }

    private func remaining(_ elapsed: TimeInterval) -> String {
        guard let left = session.remaining.map(Int.init) else { return "" }
        return styled("   \(left / 60)m \(left % 60)s left", .dim)
    }
}
