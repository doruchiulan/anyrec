import AnyRecKit
import SwiftUI

/// The choices people were otherwise walked through in Settings after setup. Each control
/// writes the same preference its Settings pane does.
struct WelcomeAfterCall: View {
    @Bindable var controller: RecordingController
    let access: WelcomeAccess
    @Environment(\.openSettings) private var openSettings
    @AppStorage("settingsPane") private var settingsPane = SettingsWindow.Pane.general

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WelcomeCard(
                symbol: "bell.badge", title: "When a call starts",
                detail: callStartDetail
            ) {
                Picker("When a call starts", selection: callStart) {
                    ForEach(CallStart.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            WelcomeCard(symbol: "sparkles", title: "AI provider", detail: providerDetail) {
                if let provider = controller.activeSummaryProvider {
                    Picker("AI provider", selection: Binding(get: { provider }, set: choose)) {
                        ForEach(SummaryProvider.allCases, id: \.self) { option in
                            Text(option.name).tag(option).selectionDisabled(!controller.canSummarize(with: option))
                        }
                    }
                    .labelsHidden().fixedSize()
                } else {
                    Status(text: "None installed")
                }
            }
            WelcomeCard(symbol: "text.badge.checkmark", title: "Review transcripts",
                        detail: "Fixes misheard words and works out who said what.") {
                toggle("Review transcripts", isOn: Binding(
                    get: { controller.transcriptionOptions.review },
                    set: { on in
                        if on, let provider = controller.activeSummaryProvider { controller.transcriptionOptions.reviewProvider = provider }
                        controller.transcriptionOptions.review = on
                    }))
            }
            WelcomeCard(symbol: "list.bullet.rectangle", title: "Summarize",
                        detail: "An overview, decisions and action items after each transcript.") {
                toggle("Summarize", isOn: $controller.summarizes)
            }
            WelcomeCard(symbol: "character.bubble", title: "Transcript language",
                        detail: "Translate every transcript, for example into English, once it is written.") {
                Picker("Transcript language", selection: $controller.transcriptOutputLanguage) {
                    Text("Original languages").tag(String?.none)
                    Divider()
                    ForEach(TranscriptTranslation.languages, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                .labelsHidden().fixedSize()
                .disabled(controller.activeSummaryProvider == nil)
            }
            HStack {
                Text("Ask Claude or ChatGPT about your calls by connecting them to AnyRec.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("AI Apps Settings…") {
                    settingsPane = .agents
                    openSettings()
                }
            }
            .padding(.horizontal, 4)
        }
        .task { await controller.refreshProviders() }
    }

    private var providerDetail: String {
        guard let provider = controller.activeSummaryProvider else {
            return "Install Claude Code, Codex or the Gemini CLI, or add an OpenAI API key in Settings › Transcription, to review, summarize and translate transcripts."
        }
        return "Reviews, summaries and translations send transcript text, never audio, to \(provider.company)."
    }

    private func choose(_ provider: SummaryProvider) {
        controller.summaryProvider = provider
        controller.transcriptionOptions.reviewProvider = provider
    }

    private func toggle(_ label: String, isOn: Binding<Bool>) -> some View {
        Toggle(label, isOn: isOn)
            .labelsHidden().toggleStyle(.switch)
            .disabled(controller.activeSummaryProvider == nil)
    }

    private var callStartDetail: String {
        if controller.recordsCallsAutomatically && !access.accessibility {
            return "Automatic recording is off until you allow Accessibility in the Permissions step."
        }
        if controller.offerToRecord && !access.accessibility {
            return "Allow Accessibility in the Permissions step to show reminders above Slack and Teams calls."
        }
        return "AnyRec looks for Slack and Teams call windows when a call starts."
    }

    private var callStart: Binding<CallStart> {
        Binding(
            get: { CallStart(offer: controller.offerToRecord, automatic: controller.recordsCallsAutomatically) },
            set: { choice in
                controller.offerToRecord = choice.offers
                controller.recordsCallsAutomatically = choice == .automatic
            })
    }
}

/// Settings keeps the offer and automatic recording as two switches; the welcome asks once.
enum CallStart: CaseIterable {
    case offer, automatic, nothing

    init(offer: Bool, automatic: Bool) {
        self = automatic ? .automatic : offer ? .offer : .nothing
    }

    var offers: Bool { self != .nothing }

    var name: String {
        switch self {
        case .offer: "Offer to Record"
        case .automatic: "Record Automatically"
        case .nothing: "Do Nothing"
        }
    }
}
