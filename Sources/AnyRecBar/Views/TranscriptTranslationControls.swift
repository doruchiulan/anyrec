import AnyRecKit
import SwiftUI

struct TranscriptOutputPicker: View {
    @Bindable var controller: RecordingController

    var body: some View {
        Picker("Transcript output", selection: $controller.transcriptOutputLanguage) {
            Text("Original languages").tag(String?.none)
            Divider()
            ForEach(TranscriptTranslation.languages, id: \.self) { Text($0).tag(String?.some($0)) }
        }
        if controller.transcriptOutputLanguage != nil {
            Text(controller.translationProvider.map {
                "Translation sends transcript text to \($0.company) using \($0.name)."
            } ?? "Choose a provider in Summaries to translate transcripts.")
            .settingsFooter()
        }
    }
}

struct TranscriptTranslationAction: View {
    let controller: RecordingController
    let entry: LibraryEntry
    let language: String?
    @State private var showsLanguages = false

    var body: some View {
        Button { showsLanguages = true } label: {
            if language == nil {
                Label("Translate Transcript…", systemImage: "character.bubble")
            } else {
                Label("Translate Transcript…", systemImage: "character.bubble").labelStyle(.iconOnly)
            }
        }
            .help("Translate Transcript…")
            .disabled(!controller.canTranslate(entry))
            .popover(isPresented: $showsLanguages) {
                TranslateTranscriptForm(controller: controller, entry: entry,
                                        language: language ?? controller.transcriptOutputLanguage ?? "English") {
                    showsLanguages = false
                }
            }
    }
}

private struct TranslateTranscriptForm: View {
    let controller: RecordingController
    let entry: LibraryEntry
    @State var language: String
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Translate to", selection: $language) {
                ForEach(TranscriptTranslation.languages, id: \.self) { Text($0).tag($0) }
            }
            if let provider = controller.translationProvider {
                Text("Sends transcript text to \(provider.company) using \(provider.name).")
                    .settingsFooter()
                Button("Translate") {
                    controller.translate(entry, request: .init(language: language, provider: provider))
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!controller.canTranslate(entry) || !controller.canSummarize(with: provider))
                if !controller.canSummarize(with: provider) {
                    Text("Choose an available provider in Summaries.").settingsFooter()
                }
            } else {
                Text("Choose a provider in Summaries to translate transcripts.").settingsFooter()
            }
        }
        .padding(16)
        .frame(width: 270)
    }
}

struct TranscriptTranslationStatus: View {
    let jobs: RecordingJobs
    let directory: URL

    var body: some View {
        if let item = jobs.items[directory], item.request.translation != nil {
            if item.isWorking, item.request.engine == nil || item.stage == .translating {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                    Text(item.message).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    CancelTranslationButton(jobs: jobs, directory: directory)
                }
                .padding([.horizontal, .bottom], 12)
            } else if let failure = item.result?.translationFailure {
                Notice(failure, level: .error).padding([.horizontal, .bottom], 12)
            }
        }
    }
}

struct CancelTranslationButton: View {
    let jobs: RecordingJobs
    let directory: URL

    var body: some View {
        if jobs.canCancel(directory) {
            Button("Cancel") { jobs.cancel(directory) }
                .controlSize(.small)
                .help("Stop translating. The transcript stays as it is.")
        }
    }
}
