import AnyRecKit
import SwiftUI

struct RecordingRenameSheet: View {
    let controller: RecordingController
    let entry: LibraryEntry
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusingTitle: Bool
    @State private var title: String
    @State private var error: String?

    init(controller: RecordingController, entry: LibraryEntry) {
        self.controller = controller
        self.entry = entry
        _title = State(initialValue: Wording.title(of: entry))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename Recording").font(.headline)
            TextField("Title", text: $title)
                .textFieldStyle(.roundedBorder)
                .focused($focusingTitle)
            if let error {
                Text(error).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Rename", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(RecordingTitle.cleaned(title) == nil)
            }
        }
        .padding(20)
        .frame(width: 380)
        .task { focusingTitle = true }
    }

    private func save() {
        do {
            try controller.rename(entry, to: title)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
