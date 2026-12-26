import AppKit

/// Asks "Allow Hand to control ...?". It never takes focus from the app being controlled.
@MainActor
final class PermissionPanel: NSObject {
    private(set) var target: AccessTarget?
    var isAsking: Bool { target != nil }

    private var panel: NSPanel?
    private var completion: ((PermissionAnswer) -> Void)?
    private var timeout: Timer?

    func ask(_ target: AccessTarget, action: String, _ done: @escaping (PermissionAnswer) -> Void) {
        answer(.deny)
        self.target = target
        completion = done

        // A routine lists everything it will do, so it may need several lines.
        let lines = CGFloat(min(action.count / 52 + 1, 8))
        let extra: CGFloat = (lines - 1) * 17
        let height: CGFloat = 150 + extra

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: height),
                            styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Hand"
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1) // above the highlight
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = NSView(frame: NSRect(x: 0, y: 0, width: 440, height: height))
        view.addSubview(label(target.key.hasPrefix("routine|") ? "Run \(target.title)?" : "Allow Hand to control \(target.title)?", y: 108 + extra, size: 15, bold: true))
        let detail = NSTextField(wrappingLabelWithString: action)
        detail.font = .systemFont(ofSize: 13)
        detail.frame = NSRect(x: 20, y: 84, width: 400, height: 20 + extra)
        view.addSubview(detail)
        view.addSubview(label("Click, or say “allow”\(target.canRemember ? ", “always allow”" : "") or “don't allow”.", y: 60, size: 13, bold: false))
        view.addSubview(button("Don't Allow", x: 16, #selector(denyClicked)))
        if target.canRemember { view.addSubview(button("Always Allow", x: 154, #selector(alwaysClicked))) }
        view.addSubview(button(target.canRemember ? "Allow Until Quit" : "Allow Once", x: 292, #selector(allowClicked)))
        panel.contentView = view

        if let area = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.midX - 220, y: area.maxY - 250))
        }
        panel.orderFrontRegardless()
        self.panel = panel
        timeout = after(30) { [weak self] in self?.answer(.deny) } // No answer means no.
    }

    /// Moves the question to the bottom of the screen if it covers what it is asking about.
    func keepClear(of target: CGRect) {
        guard let panel, let screen = NSScreen.screens.first, let area = NSScreen.main?.visibleFrame else { return }
        let covered = NSRect(x: target.minX, y: screen.frame.height - target.maxY, width: target.width, height: target.height)
        let bottom = NSPoint(x: panel.frame.minX, y: area.minY + 40)
        guard panel.frame.intersects(covered),
              !NSRect(origin: bottom, size: panel.frame.size).intersects(covered) else { return }
        panel.setFrameOrigin(bottom)
    }

    func answer(_ answer: PermissionAnswer) {
        timeout?.invalidate()
        panel?.orderOut(nil)
        panel = nil
        target = nil
        let done = completion
        completion = nil
        done?(answer)
    }

    @objc private func allowClicked() { answer(.allow) }
    @objc private func alwaysClicked() { answer(.always) }
    @objc private func denyClicked() { answer(.deny) }

    private func label(_ text: String, y: CGFloat, size: CGFloat, bold: Bool) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.frame = NSRect(x: 20, y: y, width: 400, height: 22)
        field.font = .systemFont(ofSize: size, weight: bold ? .bold : .medium)
        field.lineBreakMode = .byTruncatingMiddle
        return field
    }

    private func button(_ title: String, x: CGFloat, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.frame = NSRect(x: x, y: 14, width: 132, height: 32)
        return button
    }
}
