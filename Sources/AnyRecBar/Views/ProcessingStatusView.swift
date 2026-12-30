import SwiftUI
import AnyRecKit

struct ProcessingStatusView: View {
    @Bindable var controller: RecordingController
    let entry: LibraryEntry
    var compact = false

    private var directory: URL { entry.directory }

    var body: some View {
        if let message = controller.processingMessage(for: entry) {
            VStack(alignment: .leading, spacing: 8) {
                if controller.working.contains(directory) {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(compact ? heading : message)
                            .font(.callout).foregroundStyle(.secondary)
                        if !compact {
                            if controller.summarizing.contains(directory) {
                                Button("Cancel") { controller.cancelWork(on: directory) }.controlSize(.small)
                                    .help("Stop writing the summary.")
                            } else {
                                CancelProcessingButton(jobs: controller.processing, directory: directory)
                            }
                        }
                    }
                    .help(message)
                } else {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if controller.processing.items[directory]?.result?.issue != nil {
                        Button("Retry") { controller.processing.retry(directory) }
                    }
                }
            }
        }
    }

    private var heading: String {
        Wording.processingHeading(summarizing: controller.summarizing.contains(directory),
                                  stage: controller.processing.items[directory]?.stage)
    }
}

struct TranscriptPlaceholder: View {
    @Bindable var controller: RecordingController
    let entry: LibraryEntry

    var body: some View {
        VStack(spacing: 12) {
            if entry.noSpeechDetected {
                Text("No speech detected").font(.headline)
            } else {
                ProcessingStatusView(controller: controller, entry: entry)
                if !controller.working.contains(entry.directory) {
                    Text("No transcript yet").font(.headline)
                    if controller.canTranscribe(entry) {
                        TranscriptAction(controller: controller, entry: entry).buttonStyle(.borderedProminent)
                    } else if TranscriptionService.tracks(in: OutputPlan(directory: entry.directory)).isEmpty {
                        Text("This recording has no available audio tracks.").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 320)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
