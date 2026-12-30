import Foundation
import Testing

@testable import AnyRecKit
@testable import anyrec

@Suite("Report")
struct ReportTests {
    private func summary(endedEarly: String?, dropped: Int = 0) -> RecordingSummary {
        RecordingSummary(
            plan: OutputPlan(directory: URL(fileURLWithPath: "/tmp/call")),
            screenFrames: 100, systemAudioSamples: 50, microphoneSamples: 50,
            droppedSamples: dropped, systemAudioPeak: -12, microphonePeak: -18,
            endedEarly: endedEarly
        )
    }

    @Test("says why a recording ended by itself, above everything else it has to say")
    func endedEarly() {
        let text = Report.render(summary(endedEarly: "The window being recorded closed."))

        #expect(text.contains("The window being recorded closed."))
    }

    @Test("says nothing about the ending when the recording was stopped normally")
    func stoppedNormally() {
        #expect(!Report.render(summary(endedEarly: nil)).contains("closed"))
    }

    @Test("an audio-only summary says the screen was not asked for, rather than not captured")
    func audioOnly() {
        var summary = summary(endedEarly: nil, dropped: 10)
        #expect(Report.render(summary).contains("--fps"))
        summary.audioOnly = true

        let text = Report.render(summary)

        #expect(text.contains("not recorded — audio only"))
        #expect(text.contains("buffers dropped"))
        #expect(!text.contains("--fps"))
        #expect(!SummaryReport.merge(.ffmpegMissing, audioOnly: true).contains("screen.mov"))
        #expect(SummaryReport.merge(.ffmpegMissing).contains("screen.mov"))
    }
}
