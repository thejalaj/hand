import AppKit

/// The list of copied items. It never takes focus, so Paste goes to the app in use.
@MainActor
final class CopiedWindow: NSObject {
    var onPaste: (CopiedItem) -> Void = { _ in }
    var onRemind: (CopiedItem, When) -> Void = { _, _ in }

    private let clipboard: Clipboard
    private var panel: NSPanel?
    private let tabs = NSSegmentedControl(labels: ["Recent", "Important"], trackingMode: .selectOne, target: nil, action: nil)
    private let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 330))
    private var shown: [CopiedItem] = []

    init(clipboard: Clipboard) {
        self.clipboard = clipboard
        super.init()
    }

    func show(important: Bool = false) {
        tabs.selectedSegment = important ? 1 : 0
        if panel == nil { build() }
        refresh()
        panel?.orderFrontRegardless()
    }

    private func build() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 376), styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Copied Items"
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 460, height: 376))
        tabs.target = self
        tabs.action = #selector(tabChanged)
        tabs.frame = NSRect(x: 12, y: 340, width: 220, height: 26)
        content.addSubview(tabs)
        let clear = NSButton(title: "Clear Recent", target: self, action: #selector(clearClicked))
        clear.frame = NSRect(x: 336, y: 338, width: 116, height: 30)
        content.addSubview(clear)
        scroll.hasVerticalScroller = true
        content.addSubview(scroll)
        panel.contentView = content
        panel.center()
        self.panel = panel
    }

    func refresh() {
        guard let panel, panel.isVisible || shown.isEmpty else { return }
        clipboard.look()
        let isImportant = tabs.selectedSegment == 1
        shown = isImportant ? clipboard.store.important : clipboard.store.items
        let rowHeight: CGFloat = 34
        let list = TopDownView(frame: NSRect(x: 0, y: 0, width: 444, height: max(CGFloat(shown.count) * rowHeight + 8, 326)))
        if shown.isEmpty {
            let text = !clipboard.isRemembering ? "Remembering copied items is turned off." : isImportant ? "Nothing marked important yet. Click ☆ next to an item." : "Copy some text and it appears here."
            list.addSubview(label(text, x: 16, y: 16, width: 410))
        }
        for (i, item) in shown.enumerated() {
            let y: CGFloat = 4 + CGFloat(i) * rowHeight
            // The number to say: "paste 3" or "paste important 3"
            let number = label(String(i + 1), x: 8, y: y + 8, width: 24)
            number.textColor = .secondaryLabelColor
            list.addSubview(number)
            list.addSubview(button(item.isImportant ? "★" : "☆", i, x: 32, y: y, width: 28, tip: item.isImportant ? "Not important" : "Mark important", #selector(starClicked(_:))))
            let title = label(item.title, x: 64, y: y + 8, width: 222)
            title.toolTip = String(item.text.prefix(600))
            list.addSubview(title)
            let paste = button("Paste", i, x: 290, y: y, width: 64, tip: "Paste into the app you are using", #selector(pasteClicked(_:)))
            paste.isBordered = true
            paste.bezelStyle = .rounded
            list.addSubview(paste)
            let remind = NSPopUpButton(frame: NSRect(x: 356, y: y + 2, width: 56, height: 26), pullsDown: true)
            let menu = NSMenu()
            menu.addItem(NSMenuItem(title: "⏰", action: nil, keyEquivalent: ""))
            for (n, choice) in CopiedWindow.times.enumerated() {
                let entry = NSMenuItem(title: choice.0, action: #selector(remindClicked(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = [i, n]
                menu.addItem(entry)
            }
            remind.menu = menu
            remind.toolTip = "Remind me about this"
            list.addSubview(remind)
            list.addSubview(button("✕", i, x: 414, y: y, width: 26, tip: "Remove", #selector(removeClicked(_:))))
        }
        scroll.documentView = list
    }

    private static let times: [(String, When)] = [
        ("In 20 minutes", When(minutes: 20)), ("In 1 hour", When(minutes: 60)), ("In 3 hours", When(minutes: 180)),
        ("Tomorrow at 9 AM", When(day: .tomorrow, hour: 9, isAfternoon: false)), ("Monday at 9 AM", When(day: .weekday(2), hour: 9, isAfternoon: false))]

    private func label(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: 13)
        field.lineBreakMode = .byTruncatingMiddle
        field.frame = NSRect(x: x, y: y, width: width, height: 18)
        return field
    }

    private func button(_ title: String, _ row: Int, x: CGFloat, y: CGFloat, width: CGFloat, tip: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.isBordered = false
        button.tag = row
        button.toolTip = tip
        button.frame = NSRect(x: x, y: y + 2, width: width, height: 28)
        return button
    }

    private func item(_ row: Int) -> CopiedItem? { shown.indices.contains(row) ? shown[row] : nil }

    @objc private func tabChanged() { refresh() }
    @objc private func pasteClicked(_ sender: NSButton) { if let item = item(sender.tag) { onPaste(item) } }

    @objc private func starClicked(_ sender: NSButton) {
        guard let item = item(sender.tag) else { return }
        clipboard.store.mark(item, important: !item.isImportant)
        refresh()
    }

    @objc private func removeClicked(_ sender: NSButton) {
        guard let item = item(sender.tag) else { return }
        clipboard.store.remove(item)
        refresh()
    }

    @objc private func clearClicked() {
        clipboard.store.clear()
        refresh()
    }

    @objc private func remindClicked(_ sender: NSMenuItem) {
        guard let place = sender.representedObject as? [Int], place.count == 2, let item = item(place[0]) else { return }
        onRemind(item, CopiedWindow.times[place[1]].1)
    }
}

private final class TopDownView: NSView {
    override var isFlipped: Bool { true }
}
