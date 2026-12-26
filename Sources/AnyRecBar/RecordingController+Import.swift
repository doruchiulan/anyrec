import AnyRecKit
import AppKit
import UniformTypeIdentifiers

extension RecordingController {
    var canImportMedia: Bool { acceptsProcessing && mediaImportTask == nil && !isChangingRecordingsFolder }

    func importMediaPanel() {
        guard canImportMedia else { return }
        let panel = NSOpenPanel()
        panel.title = "Import Audio or Video"
        panel.message = "AnyRec will copy the files into your library and transcribe their audio using your transcription settings."
        panel.prompt = "Import"
        panel.allowedContentTypes = [.audio, .movie]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        openLibrary?()
        importMedia(panel.urls)
    }

    func importMedia(_ files: [URL]) {
        guard canImportMedia, !files.isEmpty else { return }
        let root = recordingsFolder
        let engine = engine, options = transcriptionOptions, summary = summaryRequest
        let translation = translationRequest
        let date = Date()
        mediaImportTask = Task(priority: .utility) {
            defer {
                mediaImportProgress = nil
                mediaImportTask = nil
            }
            var failures: [String] = []
            var selectNext = true
            for (index, file) in files.enumerated() {
                guard !Task.isCancelled else { break }
                mediaImportProgress = "Importing \(index + 1) of \(files.count)…"
                do {
                    let entry = try await RecordingImport.copy(file, into: root, at: date)
                    if entry.info?.imported?.hasAudio == true {
                        processing.enqueue(
                            .init(
                                transcribing: entry.directory, engine: engine, imported: true,
                                options: options, summary: summary, translation: translation))
                    }
                    await reloadLibrary()
                    if selectNext {
                        selectNext = false
                        selection = entry.directory
                        importedSelection = entry.directory
                    }
                } catch {
                    if !Task.isCancelled { failures.append("\(file.lastPathComponent)\n\(error.localizedDescription)") }
                }
            }
            if !failures.isEmpty { mediaImportError = failures.joined(separator: "\n\n") }
        }
    }
}
