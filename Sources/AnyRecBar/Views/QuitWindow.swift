import AppKit
import SwiftUI

/// Shown while a quit waits, so a quit that seems ignored says what it is waiting for.
@MainActor
final class QuitWindow: NSWindowController {
    static let identifier = NSUserInterfaceItemIdentifier("anyrec.quit")

    init(controller: RecordingController) {
        let window = NSWindow(contentViewController: NSHostingController(rootView: QuitView(controller: controller)))
        window.styleMask = [.titled]
        window.title = "Quitting AnyRec"
        window.identifier = Self.identifier
        window.animationBehavior = .none
        window.isReleasedWhenClosed = false
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func present() {
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
    }
}

struct QuitView: View {
    @Bindable var controller: RecordingController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(Wording.quitHeading(canStop: controller.canCancelAllWork)).font(.headline)
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(controller.quitBlockers, id: \.self) { Text($0).lineLimit(1).truncationMode(.middle) }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            if controller.canCancelAllWork {
                Text(Wording.quitStopNote).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Don't Quit") { controller.keepRunning() }.keyboardShortcut(.cancelAction)
                Button("Stop and Quit") { controller.cancelAllWork() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!controller.canCancelAllWork)
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}
