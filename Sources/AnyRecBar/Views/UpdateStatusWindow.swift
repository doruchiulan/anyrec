import AppKit

@MainActor
final class UpdateStatusWindow: NSWindowController {
    static let identifier = NSUserInterfaceItemIdentifier("anyrec.update-status")
    private let heading = NSTextField(labelWithString: "Update queued")
    private let detail = NSTextField(wrappingLabelWithString:
        "AnyRec will install and reopen when recording and processing have finished.")
    private let stop = NSButton(title: "Stop Processing", target: nil, action: nil)
    private let stopRow = NSStackView()
    var onStop: (() -> Void)?

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 94),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init(window: window)
        window.identifier = Self.identifier
        window.title = "Updating AnyRec"
        window.animationBehavior = .none
        window.isReleasedWhenClosed = false
        window.center()

        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        detail.textColor = .secondaryLabelColor
        let content = NSView()
        stop.target = self
        stop.action = #selector(stopProcessing)
        stop.toolTip = "Stop transcribing, translating and summarising, so the update installs sooner."
        stopRow.setViews([NSView(), stop], in: .trailing)
        stopRow.isHidden = true
        let labels = NSStackView(views: [heading, detail, stopRow])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 6
        labels.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(labels)
        window.contentView = content
        NSLayoutConstraint.activate([
            labels.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            labels.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            labels.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            labels.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            content.widthAnchor.constraint(equalToConstant: 360),
            detail.widthAnchor.constraint(equalTo: labels.widthAnchor),
            stopRow.widthAnchor.constraint(equalTo: labels.widthAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func showStop(_ visible: Bool) { stopRow.isHidden = !visible }

    @objc private func stopProcessing() { onStop?() }

    func showInstalling() {
        stopRow.isHidden = true
        heading.stringValue = "Installing update…"
        detail.stringValue = "AnyRec will reopen automatically."
    }
}
