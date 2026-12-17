import AnyRecKit
import SwiftUI

struct WelcomeTranscription: View {
    @Bindable var controller: RecordingController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WelcomeCard(symbol: "waveform", title: "Parakeet",
                        detail: "Recommended. Fast and accurate for calls in its 25 languages.", engine: .parakeet) {
                download(.parakeet, size: ParakeetSetup.pendingSize) { controller.installParakeet() }
            }
            WelcomeCard(symbol: "globe", title: "Whisper",
                        detail: "Optional. For more languages, or a second transcript for review to compare.", engine: .whisper) {
                download(.whisper, size: WhisperSetup.pendingSize) { controller.installWhisper() }
            }
            WelcomeCard(symbol: "person.wave.2", title: "Speaker recognition",
                        detail: "Puts names in the transcript instead of Speaker A and B. Import a colleague’s voices file to recognise the people they named.") {
                VStack(alignment: .trailing, spacing: 8) {
                    SpeakerModelControl(controller: controller)
                    Button("Import Voices…") { controller.importVoicesPanel() }
                }
            }
            if let failure = controller.speakerSetupFailure { Notice(failure, level: .error) }
            if offersRecordingTools {
                WelcomeCard(symbol: "film.stack", title: "Recording tools", detail: "Combine video and audio into one playable file.") {
                    SetupControl(controller: controller, target: .ffmpeg, size: FFmpegSetup.downloadSize) {
                        controller.installFFmpeg()
                    }
                }
            }
            if let failure = controller.setupFailure { Notice(failure, level: .error) }
            Text(footer).font(.callout).foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    /// Parakeet's download brings ffmpeg, so the card is only for a Mac that has the engine without it.
    private var offersRecordingTools: Bool {
        !controller.ffmpegReady && controller.readiness.of(.parakeet).isReady && controller.setupTarget != .parakeet
    }

    @ViewBuilder private func download(
        _ engine: TranscriptionEngine, size: String, start: @escaping () -> Void
    ) -> some View {
        if controller.readiness.of(engine).isReady {
            Status(text: "Ready", ready: true)
        } else {
            SetupControl(controller: controller, target: engine == .parakeet ? .parakeet : .whisper, size: size, start: start)
        }
    }

    private var footer: String {
        let later = "You can download another engine now or later in Settings."
        return controller.readiness.of(.apple).isReady
            ? "Apple transcription is already available for English calls. \(later)"
            : later
    }
}
