import Foundation

extension TranscriptStore {
    /// One transcript an engine wrote for this recording, for showing older versions.
    public struct SourceVersion: Sendable, Equatable, Identifiable {
        public enum Role: Sendable, Equatable { case selected, compared, earlier }
        public let url: URL
        public let engine: String
        public let written: Date
        public let role: Role
        public var id: URL { url }
    }

    /// Every source transcript in the folder — the selected one, the engines it was
    /// compared with, and every earlier version — newest first within each role. Older
    /// generations' transcripts are earlier versions too.
    public static func sources(in directory: URL) -> [SourceVersion] {
        sources(in: directory, roles: [.selected, .compared, .earlier]) { version, _ in version }
    }

    /// The sources with one of `roles`, in the same order, each read once. No other source is opened.
    static func sources<Value>(in directory: URL, roles: Set<SourceVersion.Role>,
                               _ value: (SourceVersion, Transcript) -> Value) -> [Value] {
        let layout = RecordingLayout(directory: directory)
        let compared = Set(selection(in: layout.directory)?.compared ?? [])
        let selected = activeTranscript(in: layout.directory)?.lastPathComponent
        let rank: (SourceVersion.Role) -> Int = { $0 == .selected ? 0 : $0 == .compared ? 1 : 2 }
        return layout.files(in: .transcripts)
            .filter { $0.lastPathComponent.hasPrefix("transcript-") && $0.pathExtension == "json" }
            .compactMap { url -> (url: URL, role: SourceVersion.Role, written: Date)? in
                let name = url.lastPathComponent
                let role: SourceVersion.Role = name == selected ? .selected : compared.contains(name) ? .compared : .earlier
                return roles.contains(role) ? (url, role, modified(url)) : nil
            }
            .sorted { (rank($0.role), $1.written) < (rank($1.role), $0.written) }
            .compactMap { file in
                Transcript.read(file.url).map {
                    value(SourceVersion(url: file.url, engine: $0.engine, written: file.written, role: file.role), $0)
                }
            }
    }
}
