import AnyRecKit
import Foundation
import Observation

/// What the library's search looks through: titles, and the text of every transcript, made
/// off the main thread. A transcript that changed is found by its previous text until the
/// new one is ready.
@MainActor @Observable
final class LibrarySearch {
    private var recordings: [URL: String] = [:]
    private var meetings: [URL: String] = [:]
    private let recordingTexts = SearchTexts<LibraryEntry> { entry in
        entry.transcript == nil ? nil : RecordingTranscript.read(in: entry.directory)?.named.plainText
    }
    private let meetingTexts = SearchTexts<SharedLibraryItem> { $0.meeting.transcript?.plainText }

    func read(_ library: [LibraryEntry]) async {
        if let texts = await recordingTexts.texts(for: library), !Task.isCancelled { recordings = texts }
    }

    func read(_ shared: [SharedLibraryItem]) async {
        if let texts = await meetingTexts.texts(for: shared), !Task.isCancelled { meetings = texts }
    }

    func results(for query: String, in entries: [LibraryEntry]) -> [LibraryEntry] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return entries }
        return entries.filter { entry in
            let texts = entry.shared == nil ? recordings : meetings
            return Wording.title(of: entry).localizedCaseInsensitiveContains(needle)
                || texts[entry.directory]?.localizedCaseInsensitiveContains(needle) == true
        }
    }
}

/// Texts kept with what each was made from, and made again only when that is no longer equal.
actor SearchTexts<Source: Equatable & Identifiable & Sendable> where Source.ID == URL {
    private var kept: [URL: (source: Source, text: String)] = [:]
    private let text: @Sendable (Source) -> String?

    init(text: @escaping @Sendable (Source) -> String?) { self.text = text }

    /// Nil once cancelled. What was made by then is kept for the run that comes next.
    func texts(for sources: [Source]) -> [URL: String]? {
        for source in sources where kept[source.id]?.source != source {
            if Task.isCancelled { return nil }
            kept[source.id] = text(source).map { (source, $0) }
        }
        guard !Task.isCancelled else { return nil }
        let listed = Set(sources.map(\.id))
        kept = kept.filter { listed.contains($0.key) }
        return kept.mapValues(\.text)
    }
}
