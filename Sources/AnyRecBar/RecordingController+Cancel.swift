import Foundation

/// Stopping background work. A merge is never stopped: it is what makes a recording one file.
extension RecordingController {
    func canCancelWork(on directory: URL) -> Bool {
        processing.canCancel(directory) || summaryTasks[directory] != nil
    }

    func cancelWork(on directory: URL) {
        processing.cancel(directory)
        summaryTasks[directory]?.cancel()
    }

    var canCancelAllWork: Bool {
        processing.canCancelAny || !summaryTasks.isEmpty || mediaImportTask != nil
    }

    func cancelAllWork() {
        processing.cancelAll()
        summaryTasks.values.forEach { $0.cancel() }
        mediaImportTask?.cancel()
    }

    func cancelSetup() { setup?.cancel() }

    func cancelSpeakerSetup() { speakerSetup?.cancel() }
}
