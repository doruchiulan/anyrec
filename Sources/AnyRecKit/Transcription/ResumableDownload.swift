import Foundation

/// Brings an asset to a temporary file, continuing a download whose connection dropped
/// from the bytes already here.
enum ResumableDownload {
    private static let lock = NSLock()
    /// Kept in memory only, so a later launch never picks a download up by itself.
    nonisolated(unsafe) private static var partials: [URL: Data] = [:]

    static func file(
        for asset: AssetDownload.Asset, pauses: [Duration],
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> URL {
        var partial = lock.withLock { partials.removeValue(forKey: asset.url) }
        var pauses = pauses[...]
        while true {
            do {
                return try await attempt(asset, resuming: partial, progress: progress)
            } catch AssetDownload.Failure.refused where partial != nil {
                /// A redirected link can have expired; the asset's own URL gets a new one.
                partial = nil
            } catch let error as URLError {
                guard let received = error.downloadTaskResumeData else { throw error }
                partial = received
                /// A timeout has already kept the user waiting a minute.
                guard error.code != .timedOut, let pause = pauses.popFirst() else {
                    lock.withLock { partials[asset.url] = received }
                    throw error
                }
                do {
                    try await Task.sleep(for: pause)
                } catch {
                    discard(received)
                    throw error
                }
            }
        }
    }

    private static func attempt(
        _ asset: AssetDownload.Asset, resuming partial: Data?,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> URL {
        let observer = Observer(asset: asset, progress: progress)
        let session = URLSession(configuration: .default, delegate: observer, delegateQueue: nil)
        let task = partial.map(session.downloadTask(withResumeData:)) ?? session.downloadTask(with: asset.url)
        do {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    observer.attach(continuation)
                    task.resume()
                }
            } onCancel: {
                task.cancel()
            }
        } catch where Task.isCancelled {
            if let received = (error as? URLError)?.downloadTaskResumeData { discard(received) }
            throw CancellationError()
        }
    }

    /// The partial file's path is private to URLSession, which deletes it with a cancelled task.
    private static func discard(_ partial: Data) {
        let session = URLSession(configuration: .default)
        session.downloadTask(withResumeData: partial).cancel()
        session.finishTasksAndInvalidate()
    }
}

/// The download is driven by a delegate rather than `URLSession.download(from:)`
/// because that one reports no progress, and 574 MB with no sign of life reads as a hang.
private final class Observer: NSObject, URLSessionDownloadDelegate {
    private let asset: AssetDownload.Asset
    private let progress: @Sendable (Int64) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private let lock = NSLock()

    init(asset: AssetDownload.Asset, progress: @escaping @Sendable (Int64) -> Void) {
        self.asset = asset
        self.progress = progress
    }

    func attach(_ continuation: CheckedContinuation<URL, Error>) {
        lock.withLock { self.continuation = continuation }
    }

    /// The temporary file is deleted the moment this returns, so it is moved aside
    /// here and verified afterwards.
    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo url: URL
    ) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(status) else {
            return finish(.failure(AssetDownload.Failure.refused(name: asset.name, status: status)))
        }
        let held = FileManager.default.temporaryDirectory
            .appendingPathComponent("anyrec-asset-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: url, to: held)
            finish(.success(held))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytes: Int64,
        totalBytesWritten written: Int64, totalBytesExpectedToWrite expected: Int64
    ) {
        progress(written)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?)
    {
        if let error { finish(.failure(error)) }
        session.finishTasksAndInvalidate()
    }

    /// Both delegate callbacks fire on a success, and resuming a continuation twice traps.
    private func finish(_ result: Result<URL, Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}
