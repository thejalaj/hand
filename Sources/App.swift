import AppKit
import ApplicationServices
import AVFoundation
import Speech

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = Hand.shared
        app.run()
    }
}

@MainActor
final class Hand: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let shared = Hand()

    private let speech = SpeechEngine()
    private let executor = Executor()
    private let bubble = StatusBubble()
    private let question = PermissionPanel()
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private lazy var panel = RoutinePanel(store: executor.routines)
    private var helpWindow: NSWindow?
    private var idleTimer: Timer?

    private let builtInHints = Hand.hints()
    private var micOn = false
    private var dictating = false

    private let settings = UserDefaults.standard
    private var locale: String { settings.string(forKey: "locale") ?? "en-IN" }
    private var needsWakeWord: Bool { settings.bool(forKey: "wakeWord") }
    private let languages = [("English (India)", "en-IN"), ("English (US)", "en-US"), ("English (UK)", "en-GB")]

    // MARK: Start

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        menu.delegate = self
        item.button?.target = self
        item.button?.action = #selector(iconClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        bubble.isEnabled = !settings.bool(forKey: "hideBubble")

        speech.onPartial = { [weak self] in self?.heardSoFar($0) }
        speech.onSentence = { [weak self] in self?.heard($0) }
        speech.onProblem = { [weak self] in self?.problem($0) }
        speech.settleDelay = { [weak self] in self?.settleDelay($0) ?? 0.8 }
        executor.routines.onChange = { [weak self] in self?.usePhrases() }
        usePhrases()
        panel.onToggleMic = { [weak self] in self?.toggleMic() }
        panel.onRun = { [weak self] in self?.executor.runNow($0) }
        panel.onShowMenu = { [weak self] in self?.showMenu(under: $0) }
        executor.onMicOff = { [weak self] in self?.turnMicOff() }
        addEditMenu()
        executor.onAppCommand = { [weak self] in self?.appCommand($0) }
        executor.askPermission = { [weak self] target, action, done in
            guard let self else { done(.deny); return }
            self.question.ask(target, action: action) { done($0) }
        }
        executor.onHighlight = { [weak self] in self?.question.keepClear(of: $0) }
        executor.report = { [weak self] outcome in
            switch outcome {
            case .done(let text): self?.bubble.show(text, .done)
            case .failed(let text): self?.bubble.show(text, .unknown)
            }
        }

        // Ask browsers and Electron apps to describe their contents as soon as they come forward.
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(frontAppChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        updateIcon()
        askForAccessibility()
        waitForHotKey()
        // The microphone stays off until fn + H.
        bubble.show("Press fn + H to talk", .asleep, for: 6)
    }

    func applicationWillTerminate(_ notification: Notification) {
        Input.releaseMouse()
        speech.stop()
    }

    @objc private func iconClicked() {
        guard let button = statusItem?.button else { return }
        if NSApplication.shared.currentEvent?.type == .rightMouseUp { showMenu(under: button) }
        else { panel.toggle(from: button, micOn: micOn) }
    }

    private func showMenu(under view: NSView) {
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height + 4), in: view)
    }

    /// Menu bar apps have no Edit menu, and without one Command-V does nothing in text fields.
    private func addEditMenu() {
        let main = NSMenu(), edit = NSMenu(title: "Edit"), holder = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        for (title, action, key) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(NSMenuItem(title: title, action: Selector((action)), keyEquivalent: key))
        }
        main.addItem(NSMenuItem(title: "Hand", action: nil, keyEquivalent: ""))
        holder.submenu = edit
        main.addItem(holder)
        NSApplication.shared.mainMenu = main
    }

    @objc private func frontAppChanged() {
        Input.stopAutoScroll() // Permission was for the app that was in front.
        executor.hideOverlay()
        if let app = NSWorkspace.shared.frontmostApplication { ScreenReader.prepare(app) }
    }

    /// Makes the user's phrases commands, and tells speech recognition to expect them.
    private func usePhrases() {
        CommandParser.userPhrases = executor.routines.phrases
        speech.hints = Array((executor.routines.all.map(\.phrase) + builtInHints).prefix(100))
    }

    private static func hints() -> [String] {
        let phrases = ["scroll down", "scroll up", "keep scrolling down", "stop", "click", "double click", "right click",
                       "show numbers", "show grid", "hide numbers", "hold mouse", "release mouse", "move mouse left",
                       "press enter", "press escape", "start dictation", "stop dictation", "stop listening",
                       "new tab", "close tab", "next tab", "go back", "volume up", "volume down", "computer",
                       "allow", "always allow", "don't allow"]
        return phrases + Executor.installedApps().map { "open " + $0.name }
    }

    // MARK: Permissions

    @discardableResult
    private func askForAccessibility() -> Bool {
        // The literal is the value of kAXTrustedCheckOptionPrompt.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    nonisolated private static func askForMicrophoneAndSpeech(_ done: @escaping @MainActor (String?) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { microphone in
            SFSpeechRecognizer.requestAuthorization { status in
                let problem = !microphone ? "Allow Hand in Privacy & Security > Microphone"
                    : status != .authorized ? "Allow Hand in Privacy & Security > Speech Recognition" : nil
                DispatchQueue.main.async { MainActor.assumeIsolated { done(problem) } }
            }
        }
    }

    // MARK: Microphone

    private func turnMicOn() {
        Hand.askForMicrophoneAndSpeech { [weak self] problem in
            guard let self else { return }
            if let problem { self.problem(problem); return }
            self.speech.start(locale: self.locale)
            self.micOn = self.speech.isRunning
            self.updateIcon()
            guard self.micOn else { return }
            self.stayOn()
            if AXIsProcessTrusted() {
                self.bubble.show(self.needsWakeWord ? "Listening. Start with “computer”" : "Listening. Say “help” for commands", .listening)
            } else {
                self.problem("Allow Hand in Privacy & Security > Accessibility")
            }
        }
    }

    /// Restarts the countdown to switching the microphone off. Only commands restart it, not background talk.
    private func stayOn() {
        idleTimer?.invalidate()
        idleTimer = after(dictating ? 60 : 20) { [weak self] in
            guard let self, self.micOn else { return }
            // "Stop" and "allow" must still be heard while something is going on.
            if self.question.isAsking || Input.isAutoScrolling || Input.isHolding { self.stayOn() } else { self.turnMicOff() }
        }
    }

    private func turnMicOff() {
        idleTimer?.invalidate()
        speech.stop()
        micOn = false
        setDictation(false)
        question.answer(.deny)
        Input.stopAutoScroll()
        Input.releaseMouse()
        executor.hideOverlay()
        updateIcon()
        bubble.show("Microphone off. fn + H to talk", .asleep)
    }

    @objc func toggleMic() { micOn ? turnMicOff() : turnMicOn() }

    private func problem(_ text: String) {
        if !speech.isRunning { micOn = false; updateIcon() }
        bubble.show(text, .problem, for: 8)
    }

    /// The open hand in the menu bar. A template image, so macOS colors it for light and dark menu bars.
    private static let menuBarIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            // Fingers and thumb: from, to
            let bones: [(NSPoint, NSPoint)] = [
                (NSPoint(x: 6.2, y: 10.5), NSPoint(x: 6.2, y: 3.6)), (NSPoint(x: 9.3, y: 10.5), NSPoint(x: 9.3, y: 2.1)),
                (NSPoint(x: 12.4, y: 10.5), NSPoint(x: 12.4, y: 3.0)), (NSPoint(x: 15.5, y: 10.5), NSPoint(x: 15.5, y: 5.6)),
                (NSPoint(x: 6.4, y: 13.6), NSPoint(x: 2.2, y: 9.2))]
            for (from, to) in bones {
                let bone = NSBezierPath()
                bone.lineWidth = 2.3
                bone.lineCapStyle = .round
                bone.move(to: from)
                bone.line(to: to)
                bone.stroke()
            }
            let palm = NSBezierPath()
            palm.move(to: NSPoint(x: 5.05, y: 10))
            palm.line(to: NSPoint(x: 16.65, y: 10))
            palm.curve(to: NSPoint(x: 11, y: 17), controlPoint1: NSPoint(x: 16.65, y: 14.6), controlPoint2: NSPoint(x: 14.2, y: 17))
            palm.curve(to: NSPoint(x: 5.5, y: 14.4), controlPoint1: NSPoint(x: 8.6, y: 17), controlPoint2: NSPoint(x: 7, y: 16.2))
            palm.close()
            palm.fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    private func updateIcon() {
        panel.updateMic(micOn)
        let button = statusItem?.button
        button?.image = dictating ? NSImage(systemSymbolName: "text.cursor", accessibilityDescription: "Hand, dictating") : Hand.menuBarIcon
        button?.appearsDisabled = !micOn // dimmed while not listening
    }

    // MARK: Hearing

    private func settleDelay(_ text: String) -> Double {
        let command = needsWakeWord ? CommandParser.stripWakeWord(text) ?? text : text
        if question.isAsking, PermissionAnswer.parse(command) != nil { return 0.8 }
        return CommandParser.settleDelay(command, overlayShown: executor.overlayShown, dictating: dictating)
    }

    private func heardSoFar(_ text: String) {
        guard !needsWakeWord || dictating || CommandParser.stripWakeWord(text) != nil else { return }
        bubble.show(text, .listening)
    }

    private func heard(_ sentence: String) {
        if question.isAsking { heardAnswer(sentence); return }
        if dictating { stayOn(); dictate(sentence); return }
        var text = sentence
        if needsWakeWord {
            guard let command = CommandParser.stripWakeWord(sentence) else { return }
            text = command
        }
        let commands = CommandParser.parse(text, overlayShown: executor.overlayShown)
        guard let commands else {
            if !text.isEmpty { bubble.show("? " + text, .unknown, for: 1.5) }
            return
        }
        guard AXIsProcessTrusted() else {
            problem("Allow Hand in Privacy & Security > Accessibility")
            return
        }
        stayOn()
        executor.run(commands)
    }

    /// While a permission question is open, only an answer, "stop" or "stop listening" counts.
    private func heardAnswer(_ sentence: String) {
        let text = needsWakeWord ? CommandParser.stripWakeWord(sentence) : sentence
        if let text {
            if let answer = PermissionAnswer.parse(text) { stayOn(); question.answer(answer); return }
            if let commands = CommandParser.parse(text), commands == [.stop] || commands == [.sleep] {
                question.answer(.deny)
                executor.run(commands)
                return
            }
        }
        // Keep dictated words; they are typed only if permission is given.
        if dictating { dictate(sentence) } else if text != nil { bubble.show("Say “allow” or “don't allow”", .unknown) }
    }

    private func dictate(_ sentence: String) {
        let words = sentence.split(separator: " ").map(String.init)
        let tail = words.suffix(2).map(CommandParser.clean)
        if tail == ["stop", "dictation"] || tail == ["stop", "typing"] {
            let before = words.dropLast(2).joined(separator: " ")
            if !before.isEmpty { executor.run([.type(before)], inOrder: true) }
            setDictation(false)
            bubble.show("Dictation off", .done)
            return
        }
        switch words.map(CommandParser.clean).joined(separator: " ") {
        case "new line": executor.run([.key(KeyCombo(key: "return"), 1)], inOrder: true)
        case "new paragraph": executor.run([.key(KeyCombo(key: "return"), 2)], inOrder: true)
        case "scratch that": executor.run([.scratchThat], inOrder: true)
        default: executor.run([.type(sentence + " ")], inOrder: true)
        }
    }

    private func setDictation(_ on: Bool) {
        dictating = on
        speech.dictating = on
        updateIcon()
    }

    private func appCommand(_ command: Command) {
        switch command {
        case .sleep: turnMicOff()
        case .wake: bubble.show("Listening", .listening)
        case .dictation(let on):
            setDictation(on)
            stayOn()
            bubble.show(on ? "Dictating. Say “stop dictation” to end" : "Dictation off", .done, for: 4)
        case .help: showHelp()
        case .routine(let id):
            // Nothing is ticked yet: open the panel at that phrase.
            if let button = statusItem?.button { panel.show(id, from: button, micOn: micOn) }
        default: break
        }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(menu, micOn ? "Turn Microphone Off   fn H" : "Turn Microphone On   fn H", #selector(toggleMic))
        let status = NSMenuItem(title: !micOn ? "Not listening" : speech.onDevice ? "Speech stays on this Mac" : "Speech is processed by Apple",
                                action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        add(menu, "Commands…", #selector(showHelp))
        add(menu, "Only Obey After “Computer”", #selector(toggleWakeWord), on: needsWakeWord)
        add(menu, "Show Status Bubble", #selector(toggleBubble), on: bubble.isEnabled)
        let language = NSMenuItem(title: "Language", action: nil, keyEquivalent: "")
        let choices = NSMenu()
        for (title, id) in languages {
            add(choices, title, #selector(chooseLanguage(_:)), on: id == locale).representedObject = id
        }
        language.submenu = choices
        menu.addItem(language)
        let allowed = NSMenuItem(title: "Always Allowed", action: nil, keyEquivalent: "")
        let list = NSMenu()
        for (key, title) in executor.permissions.always.sorted(by: { $0.value < $1.value }) {
            add(list, "Remove \(title)", #selector(forget(_:))).representedObject = key
        }
        if executor.permissions.always.isEmpty { list.addItem(NSMenuItem(title: "Nothing yet", action: nil, keyEquivalent: "")) }
        allowed.submenu = list
        menu.addItem(allowed)
        add(menu, "Ask Again for Everything", #selector(forgetAll))
        if !AXIsProcessTrusted() { add(menu, "⚠️ Allow Accessibility…", #selector(openAccessibilitySettings)) }
        menu.addItem(.separator())
        add(menu, "Quit Hand", #selector(quit))
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, on: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
        menu.addItem(item)
        return item
    }

    @objc private func toggleWakeWord() { settings.set(!needsWakeWord, forKey: "wakeWord") }

    @objc private func forget(_ sender: NSMenuItem) {
        if let key = sender.representedObject as? String { executor.permissions.forget(key) }
    }

    @objc private func forgetAll() {
        Input.stopAutoScroll()
        executor.permissions.forgetAll()
        bubble.show("Hand will ask again for every app and site", .done)
    }

    @objc private func toggleBubble() {
        bubble.isEnabled.toggle()
        settings.set(!bubble.isEnabled, forKey: "hideBubble")
    }

    @objc private func chooseLanguage(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        settings.set(id, forKey: "locale")
        if micOn { turnMicOn() }
    }

    @objc private func openAccessibilitySettings() {
        askForAccessibility()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quit() { NSApplication.shared.terminate(nil) }

    @objc private func showHelp() {
        if helpWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 620),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "What you can say"
            window.isReleasedWhenClosed = false
            let scroll = NSTextView.scrollableTextView()
            if let text = scroll.documentView as? NSTextView {
                text.isEditable = false
                text.textContainerInset = NSSize(width: 18, height: 18)
                text.font = .systemFont(ofSize: 14)
                text.string = helpText
            }
            window.contentView = scroll
            window.center()
            helpWindow = window
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        helpWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: fn + H

    /// macOS only allows this once Accessibility is on, so keep trying until it is.
    private func waitForHotKey() {
        let ready = HotKey.start { DispatchQueue.main.async { MainActor.assumeIsolated { Hand.shared.toggleMic() } } }
        if !ready { after(2) { [weak self] in self?.waitForHotKey() } }
    }
}

private let helpText = """
SCROLL
scroll down  ·  scroll up a little  ·  scroll down a lot  ·  scroll down 3 times
keep scrolling down  ·  faster  ·  slower  ·  stop
go to top  ·  go to bottom  ·  page down

CLICK
click  ·  double click  ·  right click  (where the pointer is)
click Save  ·  click Sign in  (anything you can see, by its name)
show numbers, then say a number  ·  right click 12
show grid, then 1 to 9 to zoom in, then click

MOUSE
move mouse left 200  ·  move mouse up a little
hold mouse, then move, then drop

TYPE
type hello world  ·  type weather in Jaipur and press enter
start dictation  ·  new line  ·  scratch that  ·  stop dictation

KEYS
press enter  ·  press command shift T  ·  press down 3 times
copy  ·  paste  ·  undo  ·  select all  ·  save  ·  find  ·  delete word

APPS AND WEB
open Notes  ·  switch to Chrome  ·  close window  ·  minimize  ·  quit app
go to YouTube  ·  go to github dot com  ·  search for flights to Hanoi
new tab  ·  close tab  ·  next tab  ·  go back  ·  refresh

SOUND
volume up  ·  volume down  ·  mute  ·  play  ·  pause  ·  next song

YOUR OWN PHRASES
start my day  ·  close my day  ·  close everything  ·  anything you add
(click the Hand icon to write phrases and choose what they do)

PERMISSION
allow  (until you quit Hand)  ·  always allow  ·  don't allow

HAND
fn + H turns the microphone on or off
stop listening  ·  help

Join steps with “then”: new tab then type hello and press enter
The microphone switches itself off after 20 seconds without a command,
or a minute of silence while dictating.
"""
