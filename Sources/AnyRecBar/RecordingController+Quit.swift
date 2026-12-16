import Foundation

/// A quit mid-recording would leave three files with no moov atom, which nothing can
/// open, so quitting waits for the writers to finalise, exactly as the terminal's signal
/// handling does. It also waits for background work, which the quit window offers to stop.
extension RecordingController {
    var mustWaitToQuit: Bool {
        isRecording || phase == .starting || !working.isEmpty || mediaImportTask != nil
    }

    /// What the quit window lists: one line per thing still running.
    var quitBlockers: [String] {
        var lines: [String] = []
        if isRecording || phase == .starting { lines.append("Saving the recording…") }
        if mediaImportTask != nil { lines.append(mediaImportProgress ?? "Importing…") }
        for directory in working.sorted(by: { $0.path < $1.path }) {
            let title = library.first { $0.directory == directory }.map(Wording.title(of:)) ?? directory.lastPathComponent
            let stage = Wording.processingHeading(summarizing: summarizing.contains(directory),
                                                  stage: processing.items[directory]?.stage)
            lines.append("\(title): \(stage)")
        }
        return lines
    }

    /// False when nothing holds the quit back. Otherwise `reply` is called once: true when
    /// everything has finished, false when the person chooses Don't Quit.
    func requestQuit(reply: @escaping @MainActor (Bool) -> Void) -> Bool {
        /// Stopped, never waited for: a compression can take twenty minutes, and the next
        /// launch picks it up again.
        compressor.stop()
        if isQuitting { return true }
        guard mustWaitToQuit else { return false }
        isQuitting = true
        quitReply = reply
        quitWait = Task {
            await finishBeforeQuitting()
            guard !Task.isCancelled else { return }
            answerQuit(true)
        }
        return true
    }

    /// Don't Quit: whatever was running carries on.
    func keepRunning() {
        guard isQuitting else { return }
        quitWait?.cancel()
        quitWait = nil
        isQuitting = false
        answerQuit(false)
    }

    private func answerQuit(_ terminate: Bool) {
        let reply = quitReply
        quitReply = nil
        reply?(terminate)
    }

    private func finishBeforeQuitting() async {
        /// Quitting while the stream is still coming up would reply before there is
        /// anything to stop, and the recording would start into a dying app.
        while phase == .starting || phase == .stopping, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard !Task.isCancelled else { return }
        /// Its own task, so Don't Quit can never cut a recording's save short.
        await Task { await stop() }.value
        while !Task.isCancelled {
            await mediaImportTask?.value
            await processing.waitUntilIdle()
            for task in summaryTasks.values { await task.value }
            guard mustWaitToQuit else { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}
