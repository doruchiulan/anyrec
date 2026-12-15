import Foundation

extension TranscriptTranslation {
    public struct Document: Equatable, Sendable {
        public let fileName: String
        public let markdown: String
    }

    /// The translated transcript as a Markdown file, laid out like `Transcript.md`.
    public func document(of transcript: Transcript, title: String) -> Document {
        let heading = "\(title) (\(language))"
        let translated = Transcript(
            utterances: utterances(for: transcript.utterances), language: nil,
            engine: "\(transcript.engine), translated into \(language)", notes: transcript.notes)
        let name = RecordingMedia.capped(RecordingMedia.sanitized(heading), bytes: 200)
        return Document(fileName: "\(name.isEmpty ? "Transcript" : name).md", markdown: translated.markdown(title: heading))
    }
}
