import Foundation

public enum RecordingTitle {
    static let fileName = "recording-title.txt"

    public enum Failure: LocalizedError, Equatable {
        case invalidTitle, missingRecording

        public var errorDescription: String? {
            switch self {
            case .invalidTitle: "Enter a title on one line."
            case .missingRecording: "This recording is no longer in the library."
            }
        }
    }

    public static func cleaned(_ title: String) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.rangeOfCharacter(from: .newlines) == nil else { return nil }
        return trimmed
    }

    public static func read(in directory: URL) -> String? {
        let file = RecordingLayout(directory: directory).readURL(fileName)
        guard file.resolvingSymlinksInPath().path == file.path,
              (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return (try? String(contentsOf: file, encoding: .utf8)).flatMap(cleaned)
    }

    static func title(in directory: URL, info: RecordingInfo?) -> String {
        read(in: directory) ?? info?.title ?? directory.lastPathComponent
    }

    public static func write(_ title: String, in directory: URL) throws {
        guard let title = cleaned(title) else { throw Failure.invalidTitle }
        guard RecordingLibrary.isRecording(directory) else { throw Failure.missingRecording }
        let layout = RecordingLayout(directory: directory)
        try Data(title.utf8).write(to: layout.writeURL(fileName), options: .atomic)
    }
}
