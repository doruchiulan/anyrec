import AnyRecKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct RecordingInspector: View {
    @Bindable var controller: RecordingController
    let entry: LibraryEntry
    let recording: OpenRecording
    @Binding var showsInspector: Bool
    @State private var tab = Tab.transcript
    enum Tab: String, CaseIterable { case transcript = "Transcript", tracks = "Tracks", files = "Files" }

    private var playback: Playback { recording.playback }
    private var transcript: Transcript? { recording.transcript }
    private var lines: [Utterance] {
        recording.showsOriginalTranscript ? recording.lines : recording.translatedLines ?? recording.lines
    }

    var body: some View {
        ResizeViewport { content.scrollIndicators(.never) }
            .inspectorColumnWidth(min: 300, ideal: 400, max: 600)
            .onChange(of: recording.transcriptFilter) { _, filter in if filter != nil { tab = .transcript } }
            /// Only while shown: a collapsed inspector still contributes its toolbar items,
            /// which then crowded into the page's section with nothing under them.
            .toolbar {
                if showsInspector {
                    if #available(macOS 26, *) {
                        ToolbarSpacer(.flexible)
                    }
                    ToolbarItem {
                        Picker("Inspector tab", selection: $tab) {
                            ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    if #available(macOS 26, *) {
                        ToolbarSpacer(.flexible)
                    }
                    ToolbarItem { InspectorToggle(shown: $showsInspector) }
                }
            }
    }

    private var content: some View {
        VStack(spacing: 0) {
            if tab == .transcript, transcript != nil {
                HStack {
                    TranscriptFilter(lines: lines, meName: recording.voices?.meName,
                                     filter: Binding(get: { recording.transcriptFilter }, set: { recording.transcriptFilter = $0 }))
                    Spacer()
                    if entry.shared == nil { TranscriptAction(controller: controller, entry: entry) }
                }
                .padding(12)
                if entry.shared == nil {
                    translationToolbar
                    TranscriptTranslationStatus(jobs: controller.processing, directory: entry.directory)
                }
                Divider()
            }
            Group {
                if tab == .transcript {
                    transcriptLines
                } else {
                    ScrollView {
                        Group {
                            if tab == .tracks { tracks } else { files }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private var translationToolbar: some View {
        let language = recording.translation?.language
        return HStack {
            if let language {
                Picker("Transcript version", selection: Bindable(recording).showsOriginalTranscript) {
                    Text("Original").tag(true)
                    Text(language).tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Spacer()
                Button("Copy Translation", systemImage: "document.on.document") { copyTranslation() }
                    .labelStyle(.iconOnly)
                    .help("Copy Translation")
                Button("Save Translation as Markdown…", systemImage: "square.and.arrow.down") { saveTranslation() }
                    .labelStyle(.iconOnly)
                    .help("Save Translation as Markdown…")
            }
            TranscriptTranslationAction(controller: controller, entry: entry, language: language)
            if language == nil { Spacer() }
        }
        .padding([.horizontal, .bottom], 12)
    }

    private var translatedDocument: TranscriptTranslation.Document? {
        guard let translation = recording.translation, let transcript = recording.transcript else { return nil }
        return translation.document(of: transcript.named(recording.voices?.names ?? [:]), title: Wording.title(of: entry))
    }

    private func copyTranslation() {
        guard let document = translatedDocument else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(document.markdown, forType: .string)
    }

    private func saveTranslation() {
        guard let document = translatedDocument else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = document.fileName
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try Data(document.markdown.utf8).write(to: url, options: .atomic)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    @ViewBuilder private var transcriptLines: some View {
        if transcript != nil {
            TranscriptList(lines: lines, meName: recording.voices?.meName, playback: playback, desk: entry.shared == nil ? recording.desk : nil,
                           filter: Binding(get: { recording.transcriptFilter }, set: { recording.transcriptFilter = $0 }))
        } else if entry.shared != nil {
            Text("No transcript yet").font(.headline).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            TranscriptPlaceholder(controller: controller, entry: entry)
        }
    }

    /// The three masters, each with what it is, how big, and a switch for hearing it. The
    /// picture's master is `screen.mov` until a verified merge replaces it, then the merged file.
    private var tracks: some View {
        let files = Playback.files(of: entry)
        let rows: [(Playback.Track, URL)] = [
            files.video.map { (.video, $0) }, files.callAudio.map { (.callAudio, $0) }, files.microphone.map { (.microphone, $0) },
        ].compactMap { $0 }
        let shown = rows.filter { entry.shared != nil || FileManager.default.fileExists(atPath: $0.1.path) }
        return VStack(spacing: 0) {
            if shown.isEmpty { Text("This recording has no separate tracks.").font(.callout).foregroundStyle(.secondary).padding(12) }
            ForEach(shown, id: \.1) { track, url in
                HStack {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(Wording.trackName(track)).font(.system(size: 13))
                        Text(url.lastPathComponent).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if entry.shared != nil { SharedFileMark(file: url) }
                    Text(Wording.size(Wording.bytes(of: url))).font(.system(size: 11)).foregroundStyle(.secondary)
                    Toggle("", isOn: Binding(
                        get: { playback.enabled.contains(track) }, set: { playback.set(track, on: $0) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .accessibilityLabel("Play \(Wording.trackName(track))")
                        .disabled(!playback.available.contains(track))
                    Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless).accessibilityLabel("Show \(url.lastPathComponent) in Finder")
                }
                .padding(.horizontal, 12).frame(minHeight: 40)
                Divider()
            }
        }
    }

    private var files: some View {
        let layout = RecordingLayout(directory: entry.directory)
        let urls = (entry.shared == nil ? RecordingLayout.Place.allCases : [.top, .tracks]).flatMap { layout.files(in: $0) }
            .filter { !$0.lastPathComponent.hasPrefix(".") }
        let prefix = layout.directory.path + "/"
        func label(_ url: URL) -> String { url.path.hasPrefix(prefix) ? String(url.path.dropFirst(prefix.count)) : url.lastPathComponent }
        return VStack(spacing: 0) {
            if entry.shared == nil { RecordingLinkButton(entry: entry, publications: controller.team.copies(entry)) }
            ForEach(urls.sorted { label($0) < label($1) }, id: \.self) { url in
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    HStack {
                        Text(label(url)).font(.system(size: 13))
                        Spacer()
                        if entry.shared != nil { SharedFileMark(file: url) }
                        Text(Wording.size(Wording.bytes(of: url))).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12).frame(height: 32).contentShape(Rectangle())
                }
                .buttonStyle(HoverRowStyle())
            }
        }
    }

}

/// Which lines the transcript shows: all of them, or one speaker's, with how many each has.
/// The lines nobody claimed read as "Not sure who", as the People panel calls them.
private struct TranscriptFilter: View {
    let lines: [Utterance]
    let meName: String?
    @Binding var filter: Speaker?

    var body: some View {
        var counts: [Speaker: Int] = [:]
        var order: [Speaker] = []
        for line in lines {
            if counts[line.speaker] == nil { order.append(line.speaker) }
            counts[line.speaker, default: 0] += 1
        }
        let speakers = order.sorted { (counts[$0] ?? 0) > (counts[$1] ?? 0) }
        return Menu {
            Picker("Show", selection: $filter) {
                Text("All Lines").tag(Speaker?.none)
                Divider()
                ForEach(speakers, id: \.self) { speaker in
                    Text("\(name(speaker)) (\(counts[speaker] ?? 0))").tag(Speaker?.some(speaker))
                }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            Label(filter.map(name) ?? "All Lines",
                  systemImage: filter == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .menuStyle(.borderlessButton).fixedSize()
        .help("Show only one person's lines")
        .accessibilityLabel("Show lines from")
    }

    private func name(_ speaker: Speaker) -> String {
        speaker == .others ? "Not sure who" : Wording.label(speaker, me: meName)
    }
}

/// Highlights under the pointer, as a menu row does.
private struct HoverRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: ButtonStyle.Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .background(
                    hovering || configuration.isPressed ? Color.primary.opacity(0.07) : .clear,
                    in: RoundedRectangle(cornerRadius: 8))
                .onHover { hovering = $0 }
        }
    }
}
