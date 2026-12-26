import AppKit

/// The drop-down under the menu bar icon: microphone switch, and the phrases with their steps.
@MainActor
final class RoutinePanel: NSObject, NSPopoverDelegate {
    var onToggleMic: () -> Void = {}
    var onRun: (String) -> Void = { _ in }
    var onShowMenu: (NSView) -> Void = { _ in }

    private let store: RoutineStore
    private let popover = NSPopover()
    private var previousApp: NSRunningApplication?
    private var current = "start"
    private var confirmingDelete = false
    private var micOn = false

    private let width: CGFloat = 340
    private let content = FlippedView(frame: NSRect(x: 0, y: 0, width: 340, height: 464))
    private let micButton = NSButton(title: "", target: nil, action: nil)
    private let picker = NSPopUpButton(frame: NSRect(x: 12, y: 50, width: 240, height: 28), pullsDown: false)
    private let phraseField = NSTextField(string: "")
    private let deleteButton = NSButton(title: "Delete", target: nil, action: nil)
    private let hint = NSTextField(labelWithString: "")
    private let scroll = NSScrollView(frame: NSRect(x: 12, y: 142, width: 316, height: 214))
    private let addButton = NSPopUpButton(frame: NSRect(x: 12, y: 366, width: 150, height: 28), pullsDown: true)
    private let siteField = NSTextField(string: "")

    init(store: RoutineStore) {
        self.store = store
        super.init()
        build()
        let controller = NSViewController()
        controller.view = content
        popover.contentViewController = controller
        popover.contentSize = NSSize(width: 340, height: 464)
        popover.behavior = .transient
        popover.delegate = self
    }

    /// Hands focus back, so the next voice command reaches the app that was in use.
    func popoverDidClose(_ notification: Notification) {
        _ = commitPhrase()
        let app = NSApplication.shared
        let helpIsOpen = app.windows.contains { $0.isVisible && $0.styleMask.contains(.closable) }
        if app.isActive, !helpIsOpen { previousApp?.activate(options: []) }
        previousApp = nil
    }

    func toggle(from button: NSView, micOn: Bool) {
        if popover.isShown { popover.performClose(nil); return }
        self.micOn = micOn
        refresh()
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { previousApp = front }
        NSApplication.shared.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func show(_ id: String, from button: NSView, micOn: Bool) {
        current = id
        if popover.isShown { refresh() } else { toggle(from: button, micOn: micOn) }
    }

    func updateMic(_ on: Bool) {
        micOn = on
        micButton.title = on ? "Microphone: On" : "Microphone: Off"
    }

    // MARK: Layout

    private func build() {
        let title = NSTextField(labelWithString: "Hand")
        title.font = .systemFont(ofSize: 16, weight: .bold)
        place(title, 16, 14, 80, 22)
        setUp(micButton, #selector(micClicked))
        place(micButton, 128, 10, 140, 28)
        let more = NSButton(title: "More", target: self, action: #selector(moreClicked(_:)))
        place(more, 268, 10, 62, 28)

        picker.target = self
        picker.action = #selector(phrasePicked)
        content.addSubview(picker)
        place(NSButton(title: "New", target: self, action: #selector(newClicked)), 256, 50, 74, 28)

        let say = NSTextField(labelWithString: "When I say")
        say.font = .systemFont(ofSize: 13)
        place(say, 16, 89, 72, 20)
        phraseField.target = self
        phraseField.action = #selector(phraseEntered)
        place(phraseField, 90, 86, 162, 24)
        setUp(deleteButton, #selector(deleteClicked))
        place(deleteButton, 256, 84, 74, 28)
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        place(hint, 16, 118, width - 32, 18)

        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        content.addSubview(scroll)

        content.addSubview(addButton)
        let run = NSButton(title: "Run Now", target: self, action: #selector(runClicked))
        place(run, 232, 366, 98, 28)

        siteField.placeholderString = "Add a website, like gmail.com"
        siteField.target = self
        siteField.action = #selector(addSite)
        place(siteField, 14, 408, 236, 24)
        let addSiteButton = NSButton(title: "Add", target: self, action: #selector(addSite))
        place(addSiteButton, 256, 405, 74, 28)
        let note = NSTextField(labelWithString: "Only ticked steps run. Apps with unsaved work ask you first.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        place(note, 16, 440, width - 32, 16)
    }

    private func setUp(_ button: NSButton, _ action: Selector) {
        button.bezelStyle = .rounded
        button.target = self
        button.action = action
    }

    private func place(_ view: NSView, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        view.frame = NSRect(x: x, y: y, width: w, height: h)
        content.addSubview(view)
    }

    private func refresh() {
        updateMic(micOn)
        let routines = store.all
        if !routines.contains(where: { $0.id == current }) { current = routines.first?.id ?? "" }
        let routine = routines.first { $0.id == current }

        // Menu items, not addItem(withTitle:), which would merge equal titles.
        let menu = NSMenu()
        for routine in routines { menu.addItem(NSMenuItem(title: routine.phrase, action: nil, keyEquivalent: "")) }
        picker.menu = menu
        picker.selectItem(at: routines.firstIndex { $0.id == current } ?? -1)
        picker.isEnabled = !routines.isEmpty
        phraseField.stringValue = routine?.phrase ?? ""
        for control in [phraseField, deleteButton, addButton, siteField] as [NSControl] { control.isEnabled = routine != nil }
        confirmingDelete = false
        deleteButton.title = "Delete"
        hint.stringValue = routine == nil ? "Press New to write a phrase" : "The ticked steps run when you say it"

        let steps = routine?.steps ?? []
        let rowHeight: CGFloat = 30
        let height: CGFloat = max(CGFloat(steps.count) * rowHeight + 8, 212)
        let list = FlippedView(frame: NSRect(x: 0, y: 0, width: 298, height: height))
        if steps.isEmpty {
            let empty = NSTextField(labelWithString: "Nothing here yet. Use “Add step”.")
            empty.textColor = .secondaryLabelColor
            empty.frame = NSRect(x: 12, y: 12, width: 270, height: 20)
            list.addSubview(empty)
        }
        for (i, step) in steps.enumerated() {
            let y: CGFloat = 4 + CGFloat(i) * rowHeight
            let box = NSButton(checkboxWithTitle: step.label, target: self, action: #selector(stepToggled(_:)))
            box.state = step.enabled ? .on : .off
            box.tag = i
            box.lineBreakMode = .byTruncatingMiddle
            box.frame = NSRect(x: 10, y: y + 4, width: 244, height: 22)
            list.addSubview(box)
            let remove = NSButton(title: "✕", target: self, action: #selector(removeClicked(_:)))
            remove.isBordered = false
            remove.tag = i
            remove.toolTip = "Remove"
            remove.frame = NSRect(x: 262, y: y + 4, width: 24, height: 22)
            list.addSubview(remove)
        }
        scroll.documentView = list
        fillAddMenu()
    }

    private func fillAddMenu() {
        let menu = NSMenu()
        // A pull-down button shows its first item as its title.
        menu.addItem(NSMenuItem(title: "Add step", action: nil, keyEquivalent: ""))
        var seen = Set<String>()
        let apps = Executor.installedApps().filter { seen.insert($0.name).inserted }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
        let choices: [(String, RoutineStep.Action)] = [("Open App", .openApp), ("Quit App", .quitApp), ("Never Quit App", .keepApp)]
        for (title, action) in choices {
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let list = NSMenu()
            for app in apps {
                let item = NSMenuItem(title: app.name, action: #selector(addAppStep(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = [action.rawValue, app.name, app.url.path]
                list.addItem(item)
            }
            parent.submenu = list
            menu.addItem(parent)
        }
        menu.addItem(.separator())
        for action in [RoutineStep.Action.closeTabs, .quitOthers, .mute, .lock, .micOff] {
            let item = NSMenuItem(title: RoutineStep(action: action).label, action: #selector(addPlainStep(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action.rawValue
            menu.addItem(item)
        }
        addButton.menu = menu
    }

    // MARK: Actions

    @objc private func micClicked() { onToggleMic() }
    @objc private func moreClicked(_ sender: NSButton) { onShowMenu(sender) }

    @objc private func phrasePicked() {
        guard commitPhrase() else { selectCurrent(); return }
        let routines = store.all
        guard routines.indices.contains(picker.indexOfSelectedItem) else { return }
        current = routines[picker.indexOfSelectedItem].id
        refresh()
    }

    private func selectCurrent() {
        picker.selectItem(at: store.all.firstIndex { $0.id == current } ?? -1)
    }

    @objc private func newClicked() {
        guard commitPhrase() else { return }
        current = store.create().id
        refresh()
        hint.stringValue = "Write what you want to say, then press Return"
        phraseField.selectText(nil) // focuses the field, ready to type over
    }

    @objc private func phraseEntered() {
        if commitPhrase() { refresh() }
    }

    /// Saves an edited phrase. If it cannot be used, says why and returns false.
    private func commitPhrase() -> Bool {
        guard let saved = store.routine(current)?.phrase, phraseField.stringValue != saved else { return true }
        if let problem = store.rename(current, to: phraseField.stringValue) {
            hint.stringValue = problem
            return false
        }
        return true
    }

    /// The first press asks, the second deletes.
    @objc private func deleteClicked() {
        guard confirmingDelete else {
            confirmingDelete = true
            deleteButton.title = "Sure?"
            return
        }
        store.delete(current)
        refresh()
    }

    @objc private func runClicked() {
        guard commitPhrase() else { return }
        popover.performClose(nil)
        onRun(current)
    }

    /// Before changing steps: keep a phrase that is still being typed.
    private func changed(_ change: () -> Void) {
        guard commitPhrase() else { return }
        change()
        refresh()
    }

    @objc private func stepToggled(_ sender: NSButton) {
        var steps = store.steps(current)
        guard steps.indices.contains(sender.tag) else { return }
        steps[sender.tag].enabled = sender.state == .on
        store.save(steps, for: current)
    }

    @objc private func removeClicked(_ sender: NSButton) {
        var steps = store.steps(current)
        guard steps.indices.contains(sender.tag) else { return }
        steps.remove(at: sender.tag)
        changed { store.save(steps, for: current) }
    }

    @objc private func addAppStep(_ sender: NSMenuItem) {
        guard let parts = sender.representedObject as? [String], parts.count == 3,
              let action = RoutineStep.Action(rawValue: parts[0]),
              let id = Bundle(url: URL(fileURLWithPath: parts[2]))?.bundleIdentifier else { return }
        changed { store.add(RoutineStep(action: action, value: id, name: parts[1]), to: current) }
    }

    @objc private func addPlainStep(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = RoutineStep.Action(rawValue: raw) else { return }
        changed { store.add(RoutineStep(action: action), to: current) }
    }

    @objc private func addSite() {
        let typed = siteField.stringValue
        guard !typed.isEmpty else { return }
        guard let step = RoutineStep.website(typed) else {
            hint.stringValue = "That doesn't look like a website address"
            return
        }
        changed {
            siteField.stringValue = ""
            store.add(step, to: current)
        }
    }
}

/// Lays out from the top down.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
