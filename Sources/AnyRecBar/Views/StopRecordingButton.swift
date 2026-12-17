import SwiftUI

/// In the library window as well as the menu bar, because macOS hides menu bar items
/// that don't fit, and a recording started from a call reminder then had no stop in view.
struct StopRecordingButton: View {
    @Bindable var controller: RecordingController

    var body: some View {
        Button { Task { await controller.stop() } } label: {
            Label {
                Text(controller.phase == .stopping ? "Saving…" : "Stop \(controller.clock)").monospacedDigit()
            } icon: {
                Image(systemName: "stop.circle.fill").foregroundStyle(.red)
            }
        }
        .labelStyle(.titleAndIcon)
        .help("Stop recording and save it")
        .accessibilityLabel("Stop Recording")
        .disabled(controller.phase == .stopping)
    }
}

/// New Recording, or Stop while one runs.
struct RecordingToggleButton<Content: View>: View {
    @Bindable var controller: RecordingController
    @ViewBuilder let label: () -> Content

    var body: some View {
        if controller.isRecording {
            StopRecordingButton(controller: controller)
        } else {
            NewRecordingButton(controller: controller, label: label)
        }
    }
}
