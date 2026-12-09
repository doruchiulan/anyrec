import AnyRecKit
import Foundation

extension RecordingController {
    func canRename(_ entry: LibraryEntry) -> Bool {
        entry.shared == nil && !isChangingRecordingsFolder && !isQuitting
            && entry.directory.deletingLastPathComponent().path == RecordingLayout(directory: recordingsFolder).directory.path
    }

    func requestRename(_ entry: LibraryEntry) {
        guard canRename(entry) else { return }
        openLibrary?()
        renameRequest = entry
    }

    func rename(_ entry: LibraryEntry, to title: String) throws {
        guard canRename(entry) else { throw RecordingTitle.Failure.missingRecording }
        guard let title = RecordingTitle.cleaned(title) else { throw RecordingTitle.Failure.invalidTitle }
        if title != entry.displayTitle {
            try RecordingTitle.write(title, in: entry.directory)
            Task { await reloadLibrary() }
        }
    }
}
