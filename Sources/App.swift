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
    private let playRoom = PlayRoom()
    private let voice = Voice()
    private let updater = Updater()
    private var speechRound = 0
    /// "Ask Claude" was said without a question, so the next sentence is the question.
    private var unfinishedAsk: Ask?
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    /// Built when first opened.
    private var openedPanel: RoutinePanel?
    private var panel: RoutinePanel {
        if let openedPanel { return openedPanel }
        let new = makePanel(asWindow: false)
        openedPanel = new
        return new
    }

    private func makePanel(asWindow: Bool) -> RoutinePanel {
        let new = RoutinePanel(store: executor.routines, planner: planner, asWindow: asWindow)
        new.onSwitch = { [weak self] in self?.setEnabled($0) }
        new.onRun = { [weak self] in self?.executor.runNow($0) }
        new.onShowMenu = { [weak self] in self?.showMenu(under: $0) }
        return new
    }

    // MARK: When the menu bar icon cannot be seen

    /// Opening Hand again from Finder, Spotlight or the Dock shows its window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if voice.isTalking { hush() } else { showWindow() }
        return false
    }

    private func showWindow(phrase: String? = nil) {
        let window = openedWindow ?? makePanel(asWindow: true)
        openedWindow = window
        window.showWindow(micOn: micOn, phrase: phrase)
    }

    private var isInDock: Bool { settings.bool(forKey: "showInDock") }

    /// A crowded menu bar hides icons, on some MacBooks behind the notch. Then use the Dock instead.
    private func makeSureItCanBeSeen() {
        if isInDock { NSApplication.shared.setActivationPolicy(.regular); return }
        guard iconIsHidden, NSApplication.shared.activationPolicy() != .regular else { return }
        NSApplication.shared.setActivationPolicy(.regular)
        bubble.show("The menu bar is full, so Hand is in your Dock", .listening, for: 8)
    }

    private var iconIsHidden: Bool {
        guard let window = statusItem?.button?.window else { return true }
        // Beside a notch, icons that do not fit are placed under it.
        if let room = NSScreen.screens.first?.auxiliaryTopRightArea, window.frame.minX < room.minX { return true }
        return !window.occlusionState.contains(.visible)
    }

    /// macOS puts new icons at the far left of the others, where they are the first to disappear. Ask for a place near the clock.
    /// Moving the icon with Command and the mouse still works, because macOS then saves that place under the same name.
    private func makeStatusItem() -> NSStatusItem {
        let name = "HandIcon", place = "NSStatusItem Preferred Position " + name
        if settings.object(forKey: place) == nil { settings.set(220.0, forKey: place) } // points from the right edge
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = name
        item.isVisible = true // in case it was once dragged out of the menu bar
        return item
    }

    @objc private func toggleDock() {
        settings.set(!isInDock, forKey: "showInDock")
        NSApplication.shared.setActivationPolicy(isInDock ? .regular : .accessory)
    }
    private var openedWindow: RoutinePanel?
    private let answers = AnswerWindow()
    private lazy var copied: CopiedWindow = {
        let new = CopiedWindow(clipboard: executor.clipboard)
        new.onPaste = { [weak self] in self?.executor.clipboard.paste($0) }
        new.onRemind = { [weak self] in self?.remind($0.text, $1) }
        copiedIsOpen = true
        return new
    }()
    private var copiedIsOpen = false
    private lazy var planner: Planner = {
        let new = Planner()
        new.onChange = { [weak self] in
            self?.openedPanel?.remindersChanged()
            self?.openedWindow?.remindersChanged()
        }
        return new
    }()
    /// "Remind me about this" was said without a time, so the next sentence is the time.
    private var unfinishedReminder: String?
    /// The microphone was on when the screen went off.
    private var resumeMic = false
    private var helpWindow: NSWindow?
    private var idleTimer: Timer?

    private let builtInHints = Hand.hints()
    private var micOn = false
    /// True from the wake word until 20 seconds pass without a command.
    private var awake = false
    private var dictating = false

    private let settings = UserDefaults.standard
    private var locale: String { settings.string(forKey: "locale") ?? "en-IN" }
    private let languages = [("English (India)", "en-IN"), ("English (US)", "en-US"), ("English (UK)", "en-GB")]

    // MARK: Start

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = makeStatusItem()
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
        executor.onMicOff = { [weak self] in self?.setEnabled(false) }
        addEditMenu()
        NSApplication.shared.servicesProvider = self
        NSUpdateDynamicServices()
        executor.onAppCommand = { [weak self] in self?.appCommand($0) }
        executor.askPermission = { [weak self] target, action, done in
            guard let self else { done(.deny); return }
            self.question.ask(target, action: action) { done($0) }
            self.speak(target.key.hasPrefix("routine|") ? "Shall I run \(target.title)?" : target.key.hasPrefix("ask|") ? "Shall I send \(target.title)?" : "Can I control \(target.title)?")
        }
        voice.onTalking = { [weak self] in self?.speech.setDeaf($0) }
        playRoom.speak = { [weak self] text, delay in self?.speak(text, after: delay) }
        executor.asker.hideWindows = { [weak self] in self?.bubble.hide() }
        executor.clipboard.onChange = { [weak self] in if let self, self.copiedIsOpen { self.copied.refresh() } }
        executor.asker.onAnswer = { [weak self] ask, answer in
            guard let self else { return }
            self.answers.show(ask.assistant.name, question: ask.question, answer: answer)
            self.hush()
            // Asked for out loud, so it is read out even when replies are silent.
            after(0.3) { [weak self] in self?.voice.say(Ask.spoken(answer), always: true) }
        }
        executor.asker.onNoAnswer = { [weak self] reason in
            self?.bubble.show(reason, .problem, for: 8)
            self?.speak(reason)
        }
        answers.onStop = { [weak self] in self?.hush() }
        executor.asker.progress = { [weak self] in self?.bubble.show($0, .listening, for: 6) }
        executor.onHighlight = { [weak self] in self?.question.keepClear(of: $0) }
        executor.report = { [weak self] outcome in
            switch outcome {
            case .done(let text): self?.bubble.show(self?.playRoom.reply(text, .done) ?? text, .done)
            case .failed(let text):
                self?.bubble.show(self?.playRoom.reply(text, .confused) ?? text, .unknown)
                self?.speak(text)
            }
        }

        // An open microphone keeps a Mac from going to sleep, so let go of it while the screen is off or locked.
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(screenOff), name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(screenOn), name: NSWorkspace.screensDidWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(screenOff), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(screenOn), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(frontAppChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        updateIcon()
        after(3) { [weak self] in self?.makeSureItCanBeSeen() }
        if settings.bool(forKey: "justUpdated") {
            settings.removeObject(forKey: "justUpdated")
            after(1) { [weak self] in self?.bubble.show("Updated to Hand \(Updater.version)", .done, for: 5) }
        }
        if !isDisabled {
            executor.clipboard.start()
            askForAccessibility()
            turnMicOn()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Input.releaseMouse()
        speech.stop()
    }

    @objc private func iconClicked() {
        guard let button = statusItem?.button else { return }
        if voice.isTalking { hush(); bubble.show("Stopped reading", .done); return }
        if NSApplication.shared.currentEvent?.type == .rightMouseUp { showMenu(under: button) }
        else { panel.toggle(from: button, micOn: micOn) }
    }

    private func showMenu(under view: NSView) {
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height + 4), in: view)
    }

    /// Right-click on selected text > Services > Speak with Hand. The name must match NSMessage in Info.plist.
    @objc func speakSelection(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            bubble.show("Select some text first", .unknown)
            return
        }
        hush()
        bubble.show("Reading. Click the hand icon to stop", .done, for: 5)
        // Let the previous voice finish stopping.
        after(0.2) { [weak self] in self?.voice.say(text, always: true) }
    }

    /// Menu bar apps have no Edit menu, and without one Command-V does nothing in text fields.
    private func addEditMenu() {
        let main = NSMenu(), edit = NSMenu(title: "Edit"), holder = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        for (title, action, key) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(NSMenuItem(title: title, action: Selector((action)), keyEquivalent: key))
        }
        // Shown only when Hand is in the Dock
        let own = NSMenuItem(title: "Hand", action: nil, keyEquivalent: ""), ownMenu = NSMenu(title: "Hand")
        ownMenu.addItem(NSMenuItem(title: "Quit Hand", action: Selector(("terminate:")), keyEquivalent: "q"))
        own.submenu = ownMenu
        main.addItem(own)
        holder.submenu = edit
        main.addItem(holder)
        NSApplication.shared.mainMenu = main
    }

    @objc private func frontAppChanged() {
        Input.stopAutoScroll() // Permission was for the app that was in front.
        executor.hideOverlay()
        // Ask browsers and Electron apps to describe their contents, but only while Hand is in use.
        if awake, let app = NSWorkspace.shared.frontmostApplication { ScreenReader.prepare(app) }
    }

    @objc private func screenOff() {
        guard micOn else { return }
        resumeMic = true
        turnMicOff(quietly: true)
    }

    @objc private func screenOn() {
        guard resumeMic, !micOn else { return }
        resumeMic = false
        turnMicOn(quietly: true)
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
                       "ask Claude", "ask ChatGPT", "ask Gemini", "in the old chat", "in a new chat", "paste the last item", "mark this important", "remind me about this", "show copied items", "show my reminders", "new tab", "close tab", "next tab", "last tab", "go to the third tab", "go to the Gmail tab", "go back", "volume up", "volume down",
                       "allow", "always allow", "don't allow",
                       "let's play", "rock", "paper", "scissors", "voice racer", "Simon says", "high five", "flip a coin", "roll the dice",
                       "pick a number", "let's draw", "tell me a joke"]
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

    private func turnMicOn(quietly: Bool = false) {
        Hand.askForMicrophoneAndSpeech { [weak self] problem in
            guard let self else { return }
            if self.isDisabled { return } // switched off while macOS was asking
            if let problem { self.problem(problem); return }
            self.speech.start(locale: self.locale)
            self.micOn = self.speech.isRunning
            self.awake = false
            self.updateIcon()
            guard self.micOn else { return }
            // The orange microphone badge has just taken some of the menu bar.
            after(3) { [weak self] in self?.makeSureItCanBeSeen() }
            if !self.speech.canWait {
                // Without on-device speech, listen for commands now and switch off afterwards.
                self.awake = true
                self.updateIcon()
                self.stayOn()
                self.problem("“Hi hand” needs on-device speech. Turn on Dictation in System Settings > Keyboard")
            } else if !AXIsProcessTrusted() {
                self.problem("Allow Hand in Privacy & Security > Accessibility")
            } else if !quietly {
                self.bubble.show("Say “hi hand”", .asleep, for: 5)
            }
        }
    }

    /// Speaks if the voice is on. Whatever was still waiting to be said is dropped when Hand goes back to sleep.
    private func speak(_ text: String, after delay: Double = 0) {
        guard voice.isOn, playRoom.personality != .quiet else { return }
        let round = speechRound
        if delay == 0 { voice.say(text); return }
        after(delay) { [weak self] in
            guard let self, self.speechRound == round else { return }
            self.voice.say(text)
        }
    }

    private func hush() {
        speechRound += 1
        voice.stop()
    }

    /// `greet` is false when a command came in the same breath, so the greeting does not talk over it.
    private func wakeUp(greet: Bool = true) {
        awake = true
        speech.setWaiting(false)
        if let app = NSWorkspace.shared.frontmostApplication { ScreenReader.prepare(app) }
        updateIcon()
        stayOn()
        let hello = playRoom.say(.hello)
        bubble.show(hello, .listening, for: 4)
        // A short sound instead of words: Hand cannot listen while it talks, and people start their command right away.
        if greet, voice.isOn { NSSound(named: NSSound.Name("Pop"))?.play() }
    }

    /// Restarts the countdown to waiting for the wake word again. Only commands restart it, not background talk.
    private func stayOn() {
        idleTimer?.invalidate()
        idleTimer = after(dictating || playRoom.isDrawing ? 60 : 20) { [weak self] in
            guard let self, self.micOn, self.awake else { return }
            // "Stop" and "allow" must still be heard while something is going on.
            if self.question.isAsking || Input.isAutoScrolling || Input.isHolding || self.executor.asker.isBusy || self.voice.isTalking { self.stayOn() } else { self.waitForWakeWord() }
        }
    }

    /// Ends whatever is going on and ignores everything until the wake word.
    private func waitForWakeWord() {
        guard speech.canWait else { turnMicOff(); return }
        endActivity()
        speech.setWaiting(true)
        updateIcon()
        bubble.show(playRoom.say(.bye), .asleep)
    }

    private func endActivity() {
        idleTimer?.invalidate()
        awake = false
        unfinishedAsk = nil
        unfinishedReminder = nil
        if executor.asker.isBusy { executor.asker.cancel() } // an answer on its way may still arrive
        setDictation(false)
        question.answer(.deny)
        Input.stopAutoScroll()
        Input.releaseMouse()
        executor.hideOverlay()
        playRoom.stop()
        hush()
        if !executor.asker.isWaitingForAnswer { ScreenReader.release() } // the answer is being read from the browser
        after(5) { [weak self] in if self?.awake == false { self?.voice.unload() } }
    }

    private func turnMicOff(quietly: Bool = false) {
        speech.stop()
        micOn = false
        endActivity()
        updateIcon()
        if !quietly { bubble.show(isDisabled ? "Hand is off. Click its icon to turn it on" : "Microphone off. Click the hand icon to turn it on", .asleep) }
    }

    /// Turned off by the user. Remembered, so Hand also stays off after a restart.
    private var isDisabled: Bool { settings.bool(forKey: "disabled") }

    private func setEnabled(_ on: Bool) {
        settings.set(!on, forKey: "disabled")
        resumeMic = false
        if !on { executor.clipboard.stop(); turnMicOff(); return }
        executor.clipboard.start()
        if !AXIsProcessTrusted() { askForAccessibility() }
        turnMicOn()
    }

    @objc private func toggleEnabled() { setEnabled(!micOn) }

    private func problem(_ text: String) {
        if !speech.isRunning { micOn = false; awake = false }
        updateIcon() // also puts the switch back if turning on failed
        bubble.show(text, .problem, for: 8)
    }

    /// The open hand in the menu bar. A template image, so macOS colors it for light and dark menu bars.
    private static let menuBarIcon = drawIcon(crossedOut: false)
    private static let offIcon = drawIcon(crossedOut: true)

    private static func drawIcon(crossedOut: Bool) -> NSImage {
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
            if crossedOut {
                let slash = NSBezierPath()
                slash.lineCapStyle = .round
                slash.move(to: NSPoint(x: 2, y: 2))
                slash.line(to: NSPoint(x: 16, y: 16))
                // Cut a gap first, so the line stands out from the hand.
                NSGraphicsContext.current?.compositingOperation = .clear
                slash.lineWidth = 4.6
                slash.stroke()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                slash.lineWidth = 1.7
                slash.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private func updateIcon() {
        openedPanel?.updateMic(micOn)
        openedWindow?.updateMic(micOn)
        let button = statusItem?.button
        button?.image = dictating ? NSImage(systemSymbolName: "text.cursor", accessibilityDescription: "Hand, dictating") : micOn ? Hand.menuBarIcon : Hand.offIcon
        button?.appearsDisabled = !awake // dimmed until the wake word
    }

    // MARK: Hearing

    private func settleDelay(_ text: String) -> Double {
        if playRoom.isPlaying { return playRoom.isDrawing ? 0.7 : 0.4 }
        let afterName = CommandParser.afterWakeWord(text)
        if afterName == "", !dictating { return 0.4 }
        if unfinishedAsk != nil { return 1.8 }
        if unfinishedReminder != nil { return 1.2 }
        let command = dictating ? text : afterName ?? text
        if question.isAsking, PermissionAnswer.parse(command) != nil { return 0.8 }
        return CommandParser.settleDelay(command, overlayShown: executor.overlayShown, dictating: dictating)
    }

    private func heardSoFar(_ text: String) {
        if playRoom.isPlaying { playRoom.hearing(text); return }
        guard awake || CommandParser.afterWakeWord(text) != nil else { return }
        bubble.show(text, .listening)
    }

    private func heard(_ sentence: String) {
        if playRoom.isPlaying { heardInGame(sentence); return }
        let afterName = CommandParser.afterWakeWord(sentence)
        if !awake {
            guard let afterName else { return }
            wakeUp(greet: afterName.isEmpty)
            if afterName.isEmpty { return }
        }
        if question.isAsking { heardAnswer(sentence); return }
        if dictating { stayOn(); dictate(sentence); return }
        let text = afterName ?? sentence
        if text.isEmpty { wakeUp(); return }
        if let what = unfinishedReminder {
            unfinishedReminder = nil
            if Play.isQuit(text) || PermissionAnswer.parse(text) == .deny { bubble.show("OK, no reminder", .done); return }
            var words = text.split(separator: " ").map { CommandParser.clean(String($0)) }
            // "5" alone answers "when?", but is not a time anywhere else.
            if words.count == 1, Int(words[0]) != nil { words.insert("at", at: 0) }
            stayOn()
            if let found = When.parse(words) { remind(what, found.when) } else { bubble.show("I didn't get the time. Say it all again", .unknown) }
            return
        }
        if var ask = unfinishedAsk {
            unfinishedAsk = nil
            if Play.isQuit(text) || PermissionAnswer.parse(text) == .deny { bubble.show("OK, not asking", .done); return }
            ask.question = text
            stayOn()
            executor.run([.ask(ask)])
            return
        }
        let commands = CommandParser.parse(text, overlayShown: executor.overlayShown)
        guard let commands else {
            bubble.show("? " + text, .unknown, for: 1.5)
            return
        }
        guard AXIsProcessTrusted() else {
            problem("Allow Hand in Privacy & Security > Accessibility")
            return
        }
        stayOn()
        if executor.asker.isBusy, commands != [.stop], commands != [.sleep] {
            bubble.show("Still asking. Say “stop” to cancel", .unknown)
            return
        }
        if commands.count == 1, case .ask(let ask)? = commands.first, ask.question.isEmpty {
            unfinishedAsk = ask
            bubble.show("What should I ask \(ask.assistant.name)?", .listening, for: 10)
            return
        }
        executor.run(commands)
    }

    /// During a game nothing reaches other apps. Only another game, "stop" or "stop listening" gets out.
    private func heardInGame(_ sentence: String) {
        if Play.isQuit(sentence) { hush() }
        if playRoom.heard(sentence) { stayOn(); return }
        let commands = CommandParser.parse(CommandParser.afterWakeWord(sentence) ?? sentence)
        if commands == [.sleep] { waitForWakeWord(); return }
        if commands?.count == 1, case .play(let play)? = commands?.first { stayOn(); playRoom.start(play) }
    }

    /// While a permission question is open, only an answer, "stop" or "stop listening" counts.
    private func heardAnswer(_ sentence: String) {
        let text = CommandParser.afterWakeWord(sentence) ?? sentence
        if let answer = PermissionAnswer.parse(text) { stayOn(); question.answer(answer); return }
        if let commands = CommandParser.parse(text), commands == [.stop] || commands == [.sleep] {
            question.answer(.deny)
            executor.run(commands)
            return
        }
        // Keep dictated words; they are typed only if permission is given.
        if dictating { dictate(sentence) } else { bubble.show("Say “allow” or “don't allow”", .unknown) }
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
        case .sleep: waitForWakeWord()
        case .wake: bubble.show("Listening", .listening)
        case .dictation(let on):
            setDictation(on)
            stayOn()
            bubble.show(on ? "Dictating. Say “stop dictation” to end" : "Dictation off", .done, for: 4)
        case .help: showHelp()
        case .update: checkForUpdates()
        case .showCopied(let important): copied.show(important: important)
        case .mark(let pick, let important):
            let clipboard = executor.clipboard
            clipboard.look()
            guard let item = clipboard.store.find(pick) else { bubble.show("No copied item like that. Copy it first", .unknown); return }
            clipboard.store.mark(item, important: important)
            if copiedIsOpen { copied.refresh() }
            bubble.show((important ? "★ Important: " : "Not important: ") + item.title, .done)
        case .remind(let request):
            let text: String
            switch request.what {
            case .text(let said): text = said
            case .copied(let pick):
                executor.clipboard.look()
                guard let item = executor.clipboard.store.find(pick) else { bubble.show("Copy something first, then say it again", .unknown); return }
                text = item.text
            }
            if let when = request.when { remind(text, when); return }
            unfinishedReminder = text
            bubble.show("When should I remind you?", .listening, for: 10)
        case .showReminders:
            // Without a visible icon there is nothing to hang the drop-down on.
            if let button = statusItem?.button, !iconIsHidden { panel.showReminders(from: button, micOn: micOn) } else { showWindow() }
        case .showHand: showWindow()
        case .quitHand: quit()
        case .play(let play):
            hush()
            playRoom.start(play)
        case .routine(let id):
            // Nothing is ticked yet: open the panel at that phrase.
            if let button = statusItem?.button, !iconIsHidden { panel.show(id, from: button, micOn: micOn) } else { showWindow(phrase: id) }
        default: break
        }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(menu, micOn ? "Turn Hand Off" : "Turn Hand On", #selector(toggleEnabled))
        let status = NSMenuItem(title: isDisabled ? "Hand is off and does not listen" : AXIsProcessTrusted() ? speech.status : "Accessibility is not allowed yet", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        if micOn {
            let place = NSMenuItem(title: speech.onDevice ? "Speech stays on this Mac" : "After “hi hand”, speech is processed by Apple", action: nil, keyEquivalent: "")
            place.isEnabled = false
            menu.addItem(place)
        }
        menu.addItem(.separator())
        add(menu, "Commands…", #selector(showHelp))
        add(menu, updater.isBusy ? "Updating…" : "Check for Updates…", #selector(checkForUpdates))
        add(menu, "Copy Problem Report", #selector(copyReport))
        add(menu, "Copied Items…", #selector(showCopied))
        add(menu, "Remember Copied Items", #selector(toggleRemembering), on: executor.clipboard.isRemembering)
        add(menu, "Show Status Bubble", #selector(toggleBubble), on: bubble.isEnabled)
        add(menu, "Show in Dock", #selector(toggleDock), on: isInDock)
        let language = NSMenuItem(title: "Language", action: nil, keyEquivalent: "")
        let choices = NSMenu()
        for (title, id) in languages {
            add(choices, title, #selector(chooseLanguage(_:)), on: id == locale).representedObject = id
        }
        language.submenu = choices
        menu.addItem(language)
        let play = NSMenuItem(title: "Play", action: nil, keyEquivalent: "")
        let games = NSMenu()
        for title in Hand.games.map(\.0) { add(games, title, #selector(playChosen(_:))).representedObject = title }
        play.submenu = games
        menu.addItem(play)
        let speaking = NSMenuItem(title: "Voice", action: nil, keyEquivalent: "")
        let voices = NSMenu()
        add(voices, "Speak Replies", #selector(toggleVoice), on: voice.isOn)
        voices.addItem(.separator())
        for group in Voice.groups() {
            let parent = NSMenuItem(title: group.title, action: nil, keyEquivalent: "")
            let list = NSMenu()
            for one in group.voices { add(list, Voice.title(one), #selector(voiceChosen(_:)), on: one.identifier == voice.chosen).representedObject = one.identifier }
            parent.submenu = list
            voices.addItem(parent)
        }
        voices.addItem(.separator())
        add(voices, "Get More Free Voices…", #selector(openVoiceSettings))
        speaking.submenu = voices
        menu.addItem(speaking)
        let personality = NSMenuItem(title: "Personality", action: nil, keyEquivalent: "")
        let people = NSMenu()
        for who in Personality.allCases {
            add(people, who.title, #selector(personalityChosen(_:)), on: who == playRoom.personality).representedObject = who.rawValue
        }
        personality.submenu = people
        menu.addItem(personality)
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

    @objc private func forget(_ sender: NSMenuItem) {
        if let key = sender.representedObject as? String { executor.permissions.forget(key) }
    }

    @objc private func forgetAll() {
        Input.stopAutoScroll()
        executor.permissions.forgetAll()
        bubble.show("Hand will ask again for every app and site", .done)
    }

    private static let games: [(String, Play)] = [
        ("Rock Paper Scissors", .rockPaperScissors), ("Voice Racer", .racer), ("Simon Says", .simon), ("Draw", .draw),
        ("High Five", .highFive), ("Flip a Coin", .coin), ("Roll the Dice", .dice), ("Pick a Number", .number(100)), ("Tell Me a Joke", .joke)]

    // MARK: Reminders

    private func remind(_ text: String, _ when: When) {
        let hasTime = !when.isAllToday
        guard let date = hasTime ? when.date(from: Date()) : Date() else { bubble.show("That time has already passed", .unknown); return }
        planner.add(text, at: date, hasTime: hasTime) { [weak self] problem in
            guard let self else { return }
            if let problem { self.problem(problem); return }
            let time = Planner.say(date, hasTime: hasTime)
            self.bubble.show("⏰ \(time): \(CopiedItem(text: text).title)", .done, for: 5)
            self.speak(hasTime ? "I'll remind you \(time)" : "It's on today's list")
        }
    }

    @objc private func showCopied() { copied.show() }

    @objc private func toggleRemembering() { executor.clipboard.isRemembering.toggle() }

    // MARK: Updates

    @objc private func checkForUpdates() {
        guard !updater.isBusy else { return }
        bubble.show("Checking for updates", .listening, for: 20)
        updater.check { [weak self] result in
            guard let self else { return }
            switch result {
            case .current: self.bubble.show("Hand \(Updater.version) is up to date", .done, for: 4)
            case .failed(let reason):
                self.bubble.hide()
                _ = self.alert("Can't check for updates", reason, ["OK"])
            case .ready(let note):
                self.bubble.hide()
                let text = (note.map { $0 + "\n\n" } ?? "") + "Hand will build the new version, close and open again. This takes about a minute. macOS may ask for its permissions again."
                if self.alert("An update is ready", text, ["Update", "Later"]) { self.installUpdate() }
            }
        }
    }

    private func installUpdate() {
        bubble.show("Building the update. Hand will reopen by itself", .listening, for: 120)
        settings.set(true, forKey: "justUpdated")
        updater.install { [weak self] errors in
            guard let self else { return }
            self.settings.removeObject(forKey: "justUpdated")
            self.bubble.hide()
            _ = self.alert("The update didn't work", "Hand is still running the version you had.\n\n" + errors, ["OK"])
        }
    }

    /// True if the first button was pressed.
    private func alert(_ title: String, _ text: String, _ buttons: [String]) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        for button in buttons { alert.addButton(withTitle: button) }
        NSApplication.shared.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    @objc private func copyReport() {
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        let microphone = AVCaptureDevice.authorizationStatus(for: .audio).rawValue
        let recognition = SFSpeechRecognizer.authorizationStatus().rawValue
        let text = """
        Hand \(Updater.version) problem report (3 means allowed)
        macOS \(system)
        Accessibility \(AXIsProcessTrusted()), microphone \(microphone), speech recognition \(recognition)
        Turned off \(isDisabled), microphone on \(micOn), awake \(awake), dictating \(dictating), playing \(playRoom.isPlaying), asking \(question.isAsking), talking \(voice.isTalking)
        \(speech.report)
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        bubble.show("Copied. It contains nothing you said", .done, for: 4)
    }

    @objc private func toggleVoice() {
        voice.isOn.toggle()
        if voice.isOn { voice.say("I can talk again") }
    }

    @objc private func voiceChosen(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        voice.chosen = id
        voice.isOn = true
        voice.stop()
        voice.say("Hi! This is how I sound.")
    }

    @objc private func openVoiceSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?TextToSpeech") { NSWorkspace.shared.open(url) }
        bubble.show("Click System voice, then Manage Voices", .listening, for: 8)
    }

    @objc private func playChosen(_ sender: NSMenuItem) {
        guard let title = sender.representedObject as? String, let play = Hand.games.first(where: { $0.0 == title })?.1 else { return }
        if micOn, !awake { wakeUp() } // games need to hear you
        playRoom.start(play)
    }

    @objc private func personalityChosen(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let who = Personality(rawValue: raw) else { return }
        playRoom.start(.personality(who))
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
}

private let helpText = """
WAKE HAND
hi hand  ·  hey hand  ·  hand  ·  or in one go: hand, scroll down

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

COPIED ITEMS AND REMINDERS
paste the second last item  ·  paste 3  ·  paste the invoice link  ·  show copied items
mark this important  ·  paste important 1  ·  show important items
remind me about this at 5  ·  remind me to call Rahul in 20 minutes
remind me to submit the assignment today  ·  show my reminders

APPS AND WEB
open Notes  ·  switch to Chrome  ·  close window  ·  minimize  ·  quit app
go to YouTube  ·  go to github dot com  ·  search for flights to Hanoi
new tab  ·  close tab  ·  next tab  ·  go back  ·  refresh
go to the 3rd tab  ·  last tab  ·  4th last tab  ·  go to the Gmail tab

SOUND
volume up  ·  volume down  ·  mute  ·  play  ·  pause  ·  next song

YOUR OWN PHRASES
start my day  ·  close my day  ·  close everything  ·  anything you add
(click the Hand icon to write phrases and choose what they do)

ASK AN AI ABOUT YOUR SCREEN
ask Claude what this error means  ·  ask GPT to summarize this  ·  ask Gemini ...
ask Claude in the old chat why  ·  in a new session ask GPT ...
select an area and ask Claude ...  ·  ask Claude without a screenshot ...
Hand reads the answer aloud. Say “stop” while waiting to cancel

PLAY
let's play  (rock paper scissors)  ·  voice racer  ·  Simon says  ·  let's draw
high five  ·  flip a coin  ·  roll the dice  ·  pick a number  ·  tell me a joke
be a butler  ·  be sarcastic  ·  be filmy  ·  be friendly  ·  be quiet

PERMISSION
allow  (until you quit Hand)  ·  always allow  ·  don't allow

READ ALOUD
select any text, right-click, then Services > Speak with Hand

HAND
stop listening  ·  check for updates  ·  show hand  ·  quit hand  ·  help

Join steps with “then”: new tab then type hello and press enter
After 20 seconds without a command, or a minute of silence while dictating,
Hand goes back to waiting for “hi hand”.
"""
