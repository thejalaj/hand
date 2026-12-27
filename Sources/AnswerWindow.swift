import AppKit

/// Shows an answer while it is read aloud. It does not take focus from the app in use.
@MainActor
final class AnswerWindow: NSObject {
    var onStop: () -> Void = {}
    private var panel: NSPanel?

    func show(_ title: String, question: String, answer: String) {
        panel?.orderOut(nil)
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 320),
                            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = title
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 320))
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 44, width: 400, height: 276)
        scroll.autoresizingMask = [.width, .height]
        if let text = scroll.documentView as? NSTextView {
            text.isEditable = false
            text.textContainerInset = NSSize(width: 12, height: 12)
            text.font = .systemFont(ofSize: 14)
            text.string = "“\(question)”\n\n\(answer)"
        }
        content.addSubview(scroll)
        let stop = NSButton(title: "Stop Reading", target: self, action: #selector(stopClicked))
        stop.frame = NSRect(x: 8, y: 7, width: 120, height: 30)
        content.addSubview(stop)
        panel.contentView = content

        if let area = NSScreen.main?.visibleFrame { panel.setFrameOrigin(NSPoint(x: area.maxX - 416, y: area.maxY - 364)) }
        panel.orderFrontRegardless()
        self.panel = panel
    }

    @objc private func stopClicked() { onStop() }
}
