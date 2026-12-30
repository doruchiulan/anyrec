import AnyRecKit
import SwiftUI

struct TranscriptReviewMetadata {
    let provider: SummaryProvider?
    let failures: [String]

    init(_ current: RecordingTranscript) {
        provider = current.reviewProvider
        failures = current.reviewFailures
    }
}

/// How the selected transcript was reviewed, what could not be, and the way into every
/// version an engine wrote for this recording.
struct TranscriptReviewDetails: View {
    let directory: URL
    let review: TranscriptReviewMetadata
    @State private var sources: [TranscriptStore.SourceVersion]?
    @State private var showsSources = false

    var body: some View {
        Group {
            if let sources, review.provider != nil || sources.count > 1 || !review.failures.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Wording.reviewTitle(provider: review.provider, failed: !review.failures.isEmpty))
                                .font(.callout.bold())
                            Text(Wording.versions(sources)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("View Sources…") { showsSources = true }
                    }
                    ForEach(review.failures, id: \.self) { Notice($0, level: .advisory) }
                }
                .padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                .sheet(isPresented: $showsSources) { TranscriptSourcesView(
                    sources: sources.map { source in
                        .init(title: Wording.version(source)) { Transcript.read(source.url)?.plainText ?? "" }
                    }, failures: review.failures) }
            }
        }
        .task {
            sources = TranscriptStore.sources(in: directory)
        }
    }
}

struct TranscriptSourcesView: View {
    struct Source {
        let title: String
        let read: () -> String
        init(title: String, read: @escaping () -> String) {
            self.title = title
            self.read = read
        }
        init(title: String, text: String) { self.init(title: title) { text } }
    }

    let sources: [Source]
    let failures: [String]
    @State private var selected = 0
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Source Transcripts").font(.title2.bold())
            Picker("Version", selection: $selected) {
                ForEach(Array(sources.enumerated()), id: \.offset) { index, source in
                    Text(source.title).tag(index)
                }
            }
            ScrollView {
                Text(text).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            ForEach(failures, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(24).frame(width: 650, height: 550)
        .task(id: selected) {
            text = sources.indices.contains(selected) ? sources[selected].read() : ""
        }
    }
}
