import AppKit
import EventKit

/// Reminders and meetings by day. Today is open, other days open with a click.
@MainActor
final class DayList: NSView {
    private let planner: Planner
    private let scroll: NSScrollView
    private let footer = NSTextField(labelWithString: "")
    private var items: [AgendaItem] = []
    private var shown: [[AgendaItem]] = []
    private var sections: [AgendaSection] = []
    private var open: Set<AgendaSection.Kind> = [.today]
    private var loads = 0
    private var startsAtTop = true

    override var isFlipped: Bool { true }

    init(planner: Planner, frame: NSRect) {
        self.planner = planner
        scroll = NSScrollView(frame: NSRect(x: 12, y: 0, width: frame.width - 24, height: frame.height - 36))
        super.init(frame: frame)
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        addSubview(scroll)
        footer.font = .systemFont(ofSize: 11)
        footer.textColor = .secondaryLabelColor
        footer.frame = NSRect(x: 16, y: frame.height - 26, width: frame.width - 32, height: 16)
        addSubview(footer)
    }

    required init?(coder: NSCoder) { nil }

    /// Closes every day but today.
    func reset() {
        open = [.today]
        startsAtTop = true
        reload()
    }

    func reload() {
        loads += 1
        let load = loads
        planner.load { [weak self] items in
            guard let self, self.loads == load else { return } // a newer one is on its way
            self.items = items
            self.draw()
        }
    }

    private func draw() {
        footer.stringValue = "Say “hand, remind me to call Rahul at 5”"
        sections = planner.access(.reminder) == .allowed || planner.access(.event) == .allowed ? Agenda.sections(items) : []
        shown = sections.map(\.items)
        let list = DayRows(frame: .zero)
        let width = scroll.frame.width - 20
        var y: CGFloat = 6
        func put(_ view: NSView, x: CGFloat, height: CGFloat) {
            view.frame = NSRect(x: x, y: y, width: width - x, height: height)
            list.addSubview(view)
            y += height + 2
        }
        for (s, section) in sections.enumerated() {
            let isOpen = open.contains(section.kind)
            let header = NSButton(title: (isOpen ? "▾  " : "▸  ") + section.title(isOpen: isOpen), target: self, action: #selector(headerClicked(_:)))
            header.isBordered = false
            header.alignment = .left
            header.font = .systemFont(ofSize: 13, weight: .bold)
            header.tag = s
            header.setAccessibilityLabel(section.title(isOpen: isOpen) + (isOpen ? ", open" : ", closed"))
            put(header, x: 8, height: 24)
            guard isOpen else { continue }
            if section.items.isEmpty {
                let empty = NSTextField(labelWithString: "Nothing for today")
                empty.textColor = .secondaryLabelColor
                put(empty, x: 28, height: 20)
            }
            for (i, item) in section.items.enumerated() {
                let line = item.line(isLate: section.kind == .late)
                let box = NSButton(checkboxWithTitle: line, target: self, action: #selector(ticked(_:)))
                box.state = item.isDone ? .on : .off
                box.tag = s * 10_000 + i
                box.lineBreakMode = .byTruncatingMiddle // keeps the time in view
                box.toolTip = line
                if item.isDone { box.attributedTitle = DayList.crossedOut(line) }
                put(box, x: 26, height: 22)
            }
            y += 4
        }
        let choices: [(EKEntityType, String, String)] = [(.reminder, "Show My Reminders…", "Allow Reminders in Settings…"), (.event, "Show My Meetings…", "Allow Calendar in Settings…")]
        for (type, ask, settings) in choices {
            let access = planner.access(type)
            if access == .allowed { continue }
            let button = NSButton(title: access == .notAsked ? ask : settings, target: self, action: type == .reminder ? #selector(allowReminders) : #selector(allowMeetings))
            button.bezelStyle = .rounded
            y += 4
            put(button, x: 8, height: 28)
        }
        list.frame = NSRect(x: 0, y: 0, width: width, height: max(y + 4, scroll.frame.height - 4))
        // Keep the place when a day opens or an item is ticked.
        let place = startsAtTop ? .zero : scroll.documentVisibleRect.origin
        startsAtTop = false
        scroll.documentView = list
        list.scroll(place)
    }

    private static func crossedOut(_ text: String) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        return NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor, .strikethroughStyle: 1, .paragraphStyle: style])
    }

    @objc private func headerClicked(_ sender: NSButton) {
        guard sections.indices.contains(sender.tag) else { return }
        let kind = sections[sender.tag].kind
        if open.remove(kind) == nil { open.insert(kind) }
        draw()
    }

    @objc private func ticked(_ sender: NSButton) {
        let s = sender.tag / 10_000, i = sender.tag % 10_000
        guard shown.indices.contains(s), shown[s].indices.contains(i) else { return }
        let item = shown[s][i], isDone = sender.state == .on
        let problem = planner.setDone(item, isDone)
        if problem == nil, let n = items.firstIndex(where: { $0.id == item.id }) { items[n].isDone = isDone }
        draw()
        if let problem { footer.stringValue = problem }
    }

    @objc private func allowReminders() { planner.allow(.reminder) }
    @objc private func allowMeetings() { planner.allow(.event) }
}

private final class DayRows: NSView {
    override var isFlipped: Bool { true }
}
