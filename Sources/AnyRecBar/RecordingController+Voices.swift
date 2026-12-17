import AnyRecKit
import AppKit

/// Voices in and out as one file. Each answers in an alert, because the File menu and the
/// welcome window start them from places that have nowhere to show a result.
extension RecordingController {
    func importVoicesPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = VoiceLibrary.importTypes
        panel.message = "Choose a voices file a colleague exported from AnyRec."
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            Self.show(importVoices(from: url))
        }
    }

    func exportVoicesPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [VoiceLibrary.contentType]
        panel.nameFieldStringValue = "AnyRec Voices.\(VoiceLibrary.fileExtension)"
        panel.message = "Everyone the library knows, as one file to share. No audio is in it."
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try VoiceLibrary.load().exported().write(to: url, options: .atomic)
            } catch {
                Self.show(VoicesReport(title: "Couldn’t Export Voices", detail: error.localizedDescription, failed: true))
            }
        }
    }

    /// A colleague's voices, into the library.
    func importVoices(from url: URL) -> VoicesReport {
        do {
            var library = VoiceLibrary.load()
            let added = try library.merge(try Data(contentsOf: url))
            try library.save()
            reloadPeople()
            return VoicesReport(title: "Voices Imported", detail: Wording.imported(people: added.people, prints: added.prints))
        } catch {
            return VoicesReport(title: "Couldn’t Import Voices", detail: error.localizedDescription, failed: true)
        }
    }

    private static func show(_ report: VoicesReport) {
        let alert = NSAlert()
        alert.alertStyle = report.failed ? .warning : .informational
        alert.messageText = report.title
        alert.informativeText = report.detail
        if let window = NSApp.keyWindow { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }
}

struct VoicesReport: Equatable {
    let title: String
    let detail: String
    var failed = false
}
