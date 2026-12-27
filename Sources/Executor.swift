import AppKit

/// Carries out commands.
@MainActor
final class Executor {
    enum Outcome { case done(String), failed(String) }

    /// Called when a command needs the app itself (sleep, help, dictation).
    var onAppCommand: (Command) -> Void = { _ in }
    var onMicOff: () -> Void = {}
    var report: (Outcome) -> Void = { _ in }

    /// Asks the user about an app or website, with a short description of the command.
    var askPermission: (AccessTarget, String, @escaping @MainActor (PermissionAnswer) -> Void) -> Void = { _, _, done in done(.deny) }
    let permissions = PermissionStore()
    let routines = RoutineStore()
    let asker = Asker()
    let clipboard = Clipboard()

    private var queue: [Command] = []
    /// Called with the place being highlighted, so the question can move out of the way.
    var onHighlight: (CGRect) -> Void = { _ in }
    private let highlight = HighlightOverlay()
    private var highlightRound = 0
    private let marks = MarkOverlay()
    private var numbered: [ScreenItem] = []
    private var grid: CGRect?
    private var generation = 0
    private var typedLengths: [Int] = []

    var overlayShown: Bool { !numbered.isEmpty || grid != nil }

    /// Runs commands one after another. A failure, a refusal or a new sentence cancels the rest.
    /// `inOrder` waits for earlier commands instead, so dictated text is never lost.
    func run(_ commands: [Command], inOrder: Bool = false) {
        if inOrder, !queue.isEmpty { queue += commands; return }
        generation += 1
        queue = commands
        step(generation)
    }

    private func step(_ run: Int) {
        guard run == generation, let command = queue.first else { return }
        checkPermission(command, run) { [weak self] in
            guard let self, run == self.generation else { return }
            self.perform(command) { [weak self] outcome in
                guard let self, run == self.generation else { return }
                self.finished(command, outcome, run)
            }
        }
    }

    private func finished(_ command: Command, _ outcome: Outcome, _ run: Int) {
        report(outcome)
        guard case .done = outcome else { queue = []; return }
        queue.removeFirst()
        guard !queue.isEmpty else { return }
        // Give apps and pages time to appear before the next step.
        var pause = 0.4
        switch command {
        case .openApp: pause = 1.5
        case .website, .webSearch, .goTo: pause = 2.5
        case .type: pause = 0.1
        default: break
        }
        after(pause) { [weak self] in self?.step(run) }
    }

    // MARK: Permission

    /// Calls `go` only once the app or website this command acts on is allowed.
    private func checkPermission(_ command: Command, _ run: Int, _ go: @escaping @MainActor () -> Void) {
        let pointer = Input.mousePosition
        let decide: @MainActor (AccessTarget?, pid_t?) -> Void = { [weak self] target, pid in
            guard let self, run == self.generation else { return }
            guard let target else { self.finished(command, .failed("Can't tell which app this would control"), run); return }
            if self.permissions.isAllowed(target) { go(); return }
            let words: String
            if case .routine = command { words = self.summary(command) } else { words = "You said: " + self.summary(command) }
            self.askPermission(target, words) { [weak self] answer in
                self?.stopHighlight()
                guard let self, run == self.generation else { return }
                self.permissions.record(answer, for: target)
                if answer == .deny {
                    self.finished(command, .failed("Not allowed: \(target.title)"), run)
                } else {
                    // Check again: a different app or page may be in front by now.
                    switch command {
                    case .click, .holdMouse, .releaseMouse:
                        // The pointer may have moved to press Allow. Put it back where the command was given.
                        Input.move(to: pointer)
                        after(0.15) { [weak self] in self?.step(run) }
                    default: self.step(run)
                    }
                }
            }
            self.startHighlight(command, pid: pid, pointer: pointer)
        }

        switch command {
        // These touch no app: they only stop things, move the pointer, or change the volume.
        case .stop, .faster, .slower, .moveMouse, .showGrid, .hideOverlay, .media, .dictation, .sleep, .wake, .help, .update, .showHand, .quitHand, .play, .mark, .showCopied, .remind, .showReminders:
            go()
        case .pick where grid != nil, .clickNumber where grid != nil:
            go()

        case .click, .holdMouse, .releaseMouse:
            // The pointer may be over an app that is not in front.
            hideOverlay()
            ScreenReader.owner(at: Input.mousePosition) { [weak self] pid in
                guard let self, run == self.generation else { return }
                let own = ProcessInfo.processInfo.processIdentifier
                if let pid, pid != own, let app = NSRunningApplication(processIdentifier: pid) {
                    ScreenReader.target(of: app) { decide($0, pid) }
                } else {
                    self.frontTarget(go, decide)
                }
            }

        case .openApp(let spoken):
            guard let app = Executor.findApp(spoken) else { go(); return } // perform() reports that it does not exist
            decide(.app(id: Bundle(url: app.url)?.bundleIdentifier ?? "path:" + app.url.path, name: app.name), nil)
        case .routine(let id):
            // One question for the whole list. perform() explains an empty one.
            if routines.steps(id).contains(where: \.enabled) { decide(routines.target(id), nil) } else { go() }
        case .tab(let pick):
            // Changing tabs acts on the browser, not on the page, so one permission covers it.
            guard let app = tabApp(for: pick) else { decide(nil, nil); return }
            decide(.app(id: app.bundleIdentifier ?? "path:" + (app.bundleURL?.path ?? "unknown"), name: app.localizedName ?? "this app"), app.processIdentifier)
        case .ask(let ask): decide(ask.target, nil)
        case .goTo(_, let address):
            decide(pageTarget("https://" + (address ?? "www.google.com")), nil)
        case .website(let address):
            decide(pageTarget("https://" + address), nil)
        case .webSearch:
            decide(pageTarget("https://www.google.com"), nil)

        case .scroll, .autoScroll, .clickName, .clickNumber, .pick, .showNumbers, .type, .key, .scratchThat, .paste:
            frontTarget(go, decide)
        }
    }

    private func frontTarget(_ go: @MainActor () -> Void, _ decide: @escaping @MainActor (AccessTarget?, pid_t?) -> Void) {
        guard let app = NSWorkspace.shared.frontmostApplication else { decide(nil, nil); return }
        // Hand's own help window
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { go(); return }
        let pid = app.processIdentifier
        ScreenReader.target(of: app) { decide($0, pid) }
    }

    // MARK: Highlight

    /// Outlines what the command would act on while the question is open.
    /// Opening an app or a website has nothing on screen to outline yet, so `pid` is nil then.
    private func startHighlight(_ command: Command, pid: pid_t?, pointer: CGPoint) {
        stopHighlight()
        guard let pid else { return }
        let spot: ScreenReader.Spot
        switch command {
        case .pick(let n) where numbered.indices.contains(n - 1), .clickNumber(let n, _) where numbered.indices.contains(n - 1):
            point(at: numbered[n - 1].frame)
            return
        case .clickNumber(let n, _): spot = .named(String(n))
        case .clickName(let name, _): spot = .named(name)
        case .click, .holdMouse, .releaseMouse: spot = .at(pointer)
        case .type, .scratchThat: spot = .focusedField
        default: spot = .window
        }
        // Finding a button can take a moment, so outline the window first.
        if case .named = spot, let window = ScreenReader.windowFrame(of: pid) { highlight.show(window) }
        follow(spot, pid, highlightRound)
    }

    /// Looks again every second, in case the page scrolls or the window moves.
    private func follow(_ spot: ScreenReader.Spot, _ pid: pid_t, _ round: Int) {
        ScreenReader.frame(of: spot, in: pid) { [weak self] frame in
            guard let self, round == self.highlightRound else { return }
            if let frame { self.point(at: frame) } else { self.highlight.hide() }
            after(1) { [weak self] in
                guard let self, round == self.highlightRound else { return }
                self.follow(spot, pid, round)
            }
        }
    }

    private func point(at frame: CGRect) {
        highlight.show(frame)
        onHighlight(frame)
    }

    private func stopHighlight() {
        highlightRound += 1
        highlight.hide()
    }

    private func pageTarget(_ address: String) -> AccessTarget? {
        guard let url = URL(string: address), let browser = NSWorkspace.shared.urlForApplication(toOpen: url) else { return nil }
        return .page(url, browserID: Bundle(url: browser)?.bundleIdentifier ?? "path:" + browser.path,
                     browserName: browser.deletingPathExtension().lastPathComponent)
    }

    private func summary(_ command: Command) -> String {
        switch command {
        case .scroll(let d, _), .autoScroll(let d): return "scroll \(d.rawValue)"
        case .click(.double): return "double click"
        case .click(.right): return "right click"
        case .click: return "click"
        case .clickName(let name, _): return "click “\(name)”"
        case .clickNumber(let n, _), .pick(let n): return "click \(n)"
        case .type(let text): return "type “\(text)”"
        case .key(let combo, _): return "press " + describe(combo)
        case .openApp(let name): return "open \(name)"
        case .website(let address): return "go to \(address)"
        case .goTo(let name, _): return "go to \(name)"
        case .ask(let ask): return ask.summary
        case .tab(.number(let n)): return "go to tab \(n)"
        case .tab(.fromEnd(let n)): return n == 1 ? "go to the last tab" : "go to tab \(n) from the end"
        case .tab(.named(let name)): return "go to the “\(name)” tab"
        case .webSearch(let query): return "search for “\(query)”"
        case .showNumbers: return "show numbers"
        case .holdMouse: return "hold mouse"
        case .releaseMouse: return "release mouse"
        case .scratchThat: return "scratch that"
        case .paste: return "paste a copied item"
        case .routine(let id): return routines.steps(id).filter(\.enabled).map(\.label).joined(separator: ", ")
        default: return "a command"
        }
    }

    func hideOverlay() {
        marks.hide()
        numbered = []
        grid = nil
    }

    private func perform(_ command: Command, _ finish: @escaping @MainActor (Outcome) -> Void) {
        // Numbers are only right until something on screen changes.
        switch command {
        case .pick, .clickNumber, .click: break
        default: hideOverlay()
        }

        switch command {
        case .scroll(let direction, let amount):
            aimAtFrontWindow()
            Input.scroll(direction, amount)
            finish(.done("Scroll \(direction.rawValue)"))
        case .autoScroll(let direction):
            aimAtFrontWindow()
            Input.autoScroll(direction)
            finish(.done("Scrolling \(direction.rawValue). Say “stop”"))
        case .faster, .slower:
            let changed = Input.changeAutoScrollSpeed(faster: command == .faster)
            finish(changed ? .done(command == .faster ? "Faster" : "Slower") : .failed("Not scrolling"))
        case .stop:
            Input.stopAutoScroll()
            Input.releaseMouse()
            asker.cancel()
            finish(.done("Stopped"))

        case .click(let kind):
            hideOverlay()
            Input.click(kind)
            finish(.done(verb(kind)))
        case .pick(let n):
            pick(n, .left, finish)
        case .clickNumber(let n, let kind):
            if overlayShown { pick(n, kind, finish) } else { clickNamed(String(n), kind, finish) }
        case .clickName(let name, let kind):
            clickNamed(name, kind, finish)
        case .moveMouse(let direction, let distance):
            Input.moveBy(direction, distance)
            finish(.done("Mouse \(direction.rawValue) \(distance)"))
        case .holdMouse:
            Input.holdMouse()
            finish(.done("Holding. Move, then say “drop”"))
        case .releaseMouse:
            Input.releaseMouse()
            finish(.done("Released"))

        case .showNumbers: showNumbers(finish)
        case .showGrid:
            let pointer = Input.mousePosition
            let screen = NSScreen.screens.first { $0.topLeftFrame.contains(pointer) } ?? NSScreen.main
            showGrid(in: screen?.topLeftFrame ?? .zero)
            finish(.done("Say 1 to 9 to zoom in, then “click”"))
        case .hideOverlay: finish(.done("Hidden"))

        case .type(let text):
            type(text)
            finish(.done("Typed “\(text)”"))
        case .key(let combo, let times):
            Input.press(combo, times: times)
            finish(.done("Pressed " + describe(combo) + (times > 1 ? " ×\(times)" : "")))
        case .paste(let pick):
            clipboard.look()
            guard let item = clipboard.store.find(pick) else {
                finish(.failed(clipboard.isRemembering ? "No copied item like that. Say “show copied items”" : "Remembering copied items is off")); return
            }
            clipboard.paste(item)
            finish(.done("Pasted “\(item.title.prefix(40))”"))
        case .scratchThat:
            guard let length = typedLengths.popLast() else { finish(.failed("Nothing to remove")); return }
            Input.press(KeyCombo(key: "delete"), times: length)
            finish(.done("Removed"))

        case .openApp(let name): openApp(name, finish)
        case .website(let address): open("https://" + address, "Opening \(address)", finish)
        case .tab(let pick): goToTab(pick, finish)
        case .ask(let ask):
            let front = NSWorkspace.shared.frontmostApplication
            let browser = front.map { ScreenReader.isBrowser($0.bundleIdentifier ?? "") } == true ? front : runningBrowser()
            asker.start(ask, in: browser, finish)
        case .goTo(let name, let address):
            goToOpenTab(name) { [weak self] title in
                guard let self else { return }
                if let title { finish(.done("Moved to “\(title.prefix(40))”")) }
                else if let address { self.open("https://" + address, "Opening \(address)", finish) }
                else { self.perform(.webSearch(name), finish) }
            }
        case .webSearch(let query):
            var parts = URLComponents(string: "https://www.google.com/search")
            parts?.queryItems = [URLQueryItem(name: "q", value: query)]
            open(parts?.url?.absoluteString ?? "", "Searching “\(query)”", finish)
        case .media(let key, let times):
            Input.media(key, times: times)
            finish(.done("OK"))

        case .routine(let id): runRoutine(id, finish)

        case .dictation, .sleep, .wake, .help, .update, .showHand, .quitHand, .play, .mark, .showCopied, .remind, .showReminders:
            queue = []
            onAppCommand(command)
        }
    }

    private func type(_ text: String) {
        Input.type(text)
        typedLengths.append(text.count)
        if typedLengths.count > 50 { typedLengths.removeFirst() }
    }

    // MARK: Clicking

    /// Scrolling goes to whatever is under the pointer, so put it over the front window first.
    private func aimAtFrontWindow() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let frame = ScreenReader.windowFrame(of: app.processIdentifier),
              frame.width > 50, frame.height > 50, !frame.contains(Input.mousePosition) else { return }
        Input.move(to: CGPoint(x: frame.midX, y: frame.midY))
    }

    private func clickNamed(_ name: String, _ kind: ClickKind, _ finish: @escaping @MainActor (Outcome) -> Void) {
        hideOverlay()
        guard let app = NSWorkspace.shared.frontmostApplication else { finish(.failed("No app in front")); return }
        let started = generation
        ScreenReader.items(in: app) { [weak self] items in
            // Do not click late if something else was said, or another app came forward.
            guard let self, started == self.generation else { return }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
                finish(.failed("The front app changed")); return
            }
            guard let item = ScreenReader.match(name, in: items) else {
                finish(.failed("Can't see “\(name)”. Try “show numbers”")); return
            }
            Input.click(kind, at: CGPoint(x: item.frame.midX, y: item.frame.midY))
            finish(.done("\(self.verb(kind)) “\(item.name.prefix(40))”"))
        }
    }

    private func showNumbers(_ finish: @escaping @MainActor (Outcome) -> Void) {
        guard let app = NSWorkspace.shared.frontmostApplication else { finish(.failed("No app in front")); return }
        let started = generation
        ScreenReader.items(in: app) { [weak self] items in
            guard let self, started == self.generation else { return }
            self.numbered = items.filter(\.numbered)
            guard !self.numbered.isEmpty else {
                finish(.failed("Nothing to number here. Try “show grid”")); return
            }
            self.marks.show(tags: self.numbered.enumerated().map {
                MarkOverlay.Tag(text: String($0.offset + 1), frame: $0.element.frame)
            }, boxes: false)
            finish(.done("Say a number to click it"))
        }
    }

    private func pick(_ n: Int, _ kind: ClickKind, _ finish: @escaping @MainActor (Outcome) -> Void) {
        if let area = grid {
            guard (1...9).contains(n) else { finish(.failed("Say 1 to 9")); return }
            let cell = gridCell(n, in: area)
            Input.move(to: CGPoint(x: cell.midX, y: cell.midY))
            if cell.width < 30 || cell.height < 30 {
                hideOverlay()
                finish(.done("Pointer is there. Say “click”"))
            } else {
                showGrid(in: cell)
                finish(.done("Say 1 to 9, or “click”"))
            }
            return
        }
        guard n >= 1, n <= numbered.count else { finish(.failed("No number \(n)")); return }
        let item = numbered[n - 1]
        hideOverlay()
        Input.click(kind, at: CGPoint(x: item.frame.midX, y: item.frame.midY))
        finish(.done("\(verb(kind)) \(n)"))
    }

    private func showGrid(in area: CGRect) {
        numbered = []
        grid = area
        var tags: [MarkOverlay.Tag] = []
        for n in 1...9 {
            tags.append(MarkOverlay.Tag(text: String(n), frame: gridCell(n, in: area)))
        }
        marks.show(tags: tags, boxes: true)
    }

    /// Cell 1 to 9, left to right and top to bottom.
    private func gridCell(_ n: Int, in area: CGRect) -> CGRect {
        let width: CGFloat = area.width / 3
        let height: CGFloat = area.height / 3
        let column = CGFloat((n - 1) % 3)
        let row = CGFloat((n - 1) / 3)
        let x: CGFloat = area.minX + column * width
        let y: CGFloat = area.minY + row * height
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private func verb(_ kind: ClickKind) -> String {
        switch kind {
        case .left: return "Clicked"
        case .double: return "Double-clicked"
        case .right: return "Right-clicked"
        }
    }

    private func describe(_ combo: KeyCombo) -> String {
        var s = ""
        if combo.mods.contains(.control) { s += "⌃" }
        if combo.mods.contains(.option) { s += "⌥" }
        if combo.mods.contains(.shift) { s += "⇧" }
        if combo.mods.contains(.command) { s += "⌘" }
        return s + (combo.key.count == 1 ? combo.key.uppercased() : combo.key)
    }

    // MARK: Routines

    /// Runs a routine at once: used by "Run Now", where the click is the permission.
    func runNow(_ id: String) {
        generation += 1
        queue = []
        hideOverlay()
        runRoutine(id) { [weak self] in self?.report($0) }
    }

    private func runRoutine(_ id: String, _ finish: @escaping @MainActor (Outcome) -> Void) {
        let phrase = routines.routine(id)?.phrase ?? "That phrase"
        let steps = routines.steps(id).filter(\.enabled)
        guard !steps.isEmpty else {
            onAppCommand(.routine(id))
            finish(.failed("Tick some steps for “\(phrase)” first"))
            return
        }
        let run = generation
        if steps.contains(where: { $0.action == .closeTabs }) { closeTabs(except: QuitPlan.kept(steps)) }
        quitApps(steps)
        // Let things close before opening others, or a browser could close the page it was just given.
        let closing: Set<RoutineStep.Action> = [.closeTabs, .quitApp, .quitOthers]
        let lead: Double = steps.contains { closing.contains($0.action) } ? 1.5 : 0

        // Locking and switching the microphone off come last, whatever the order in the list.
        let final: [RoutineStep.Action] = [.lock, .micOff]
        let opening = steps.filter { $0.action == .openApp || $0.action == .website }
        var problems: [String] = []
        for (i, step) in opening.enumerated() {
            after(lead + Double(i) * 0.4) { [weak self] in
                guard let self, run == self.generation else { return } // "stop" cancels the rest
                if !self.openStep(step) { problems.append(step.name) }
            }
        }
        if steps.contains(where: { $0.action == .mute }) {
            // The mute key would unmute a Mac that is already muted.
            _ = NSAppleScript(source: "set volume output muted true")?.executeAndReturnError(nil)
        }
        let last = steps.filter { final.contains($0.action) }
        after(lead + Double(opening.count) * 0.4 + 1) { [weak self] in
            guard let self, run == self.generation else { return }
            finish(problems.isEmpty ? .done("\(phrase): done") : .failed("Couldn't open " + problems.joined(separator: ", ")))
            guard !last.isEmpty else { return }
            after(2) { [weak self] in
                guard let self, run == self.generation else { return }
                if last.contains(where: { $0.action == .micOff }) { self.onMicOff() }
                if last.contains(where: { $0.action == .lock }) { Input.press(KeyCombo(key: "q", mods: [.command, .control])) }
            }
        }
    }

    /// Closes every browser window, which closes all its tabs. The browser itself stays open.
    private func closeTabs(except kept: Set<String>) {
        for app in NSWorkspace.shared.runningApplications {
            guard let id = app.bundleIdentifier, ScreenReader.isBrowser(id), !kept.contains(id) else { continue }
            ScreenReader.closeWindows(of: app.processIdentifier)
        }
    }

    /// Asks apps to quit the normal way, so they can still offer to save.
    private func quitApps(_ steps: [RoutineStep]) {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let quitting = Set(QuitPlan.appsToQuit(steps, running: running.compactMap(\.bundleIdentifier)))
        for app in running {
            if let id = app.bundleIdentifier, quitting.contains(id) { app.terminate() }
        }
    }

    private func openStep(_ step: RoutineStep) -> Bool {
        if step.action == .website {
            guard let url = URL(string: step.value) else { return false }
            return NSWorkspace.shared.open(url)
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: step.value) else { return false }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        return true
    }

    // MARK: Apps and pages

    private static let appNicknames = [
        "chrome": "Google Chrome", "vs code": "Visual Studio Code", "vscode": "Visual Studio Code", "code": "Visual Studio Code",
        "settings": "System Settings", "word": "Microsoft Word", "excel": "Microsoft Excel", "teams": "Microsoft Teams"]

    static func installedApps() -> [(name: String, url: URL)] {
        let files = FileManager.default
        var found: [(name: String, url: URL)] = [("Finder", URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))]
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                       NSHomeDirectory() + "/Applications", "/System/Cryptexes/App/System/Applications"]
        for folder in folders {
            for file in (try? files.contentsOfDirectory(atPath: folder)) ?? [] where file.hasSuffix(".app") {
                found.append((String(file.dropLast(4)), URL(fileURLWithPath: folder + "/" + file)))
            }
        }
        return found
    }

    private static func findApp(_ spoken: String) -> (name: String, url: URL)? {
        let apps = installedApps()
        return NameMatcher.best(appNicknames[spoken] ?? spoken, in: apps.map(\.name)).map { apps[$0] }
    }

    private func openApp(_ spoken: String, _ finish: @escaping @MainActor (Outcome) -> Void) {
        guard let app = Executor.findApp(spoken) else {
            finish(.failed("No app called “\(spoken)”")); return
        }
        let title = app.name
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: app.url, configuration: configuration) { _, error in
            let failed = error != nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated { finish(failed ? .failed("Could not open \(title)") : .done("Opened \(title)")) }
            }
        }
    }

    // MARK: Tabs

    /// The front app, or for a name the browser that is running, since names nearly always mean a browser tab.
    private func tabApp(for pick: TabPick) -> NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        guard case .named = pick else { return front }
        return front.map { ScreenReader.isBrowser($0.bundleIdentifier ?? "") } == true ? front : runningBrowser() ?? front
    }

    private func runningBrowser() -> NSRunningApplication? {
        let running = NSWorkspace.shared.runningApplications.filter { ScreenReader.isBrowser($0.bundleIdentifier ?? "") }
        // Prefer the default browser if several are open.
        let usual = URL(string: "https://example.com").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
        return running.first { $0.bundleURL == usual } ?? running.first
    }

    private func goToTab(_ pick: TabPick, _ finish: @escaping @MainActor (Outcome) -> Void) {
        guard let app = tabApp(for: pick) else { finish(.failed("No app in front")); return }
        ScreenReader.selectTab(pick, in: app) { result in
            switch result {
            case .moved(let title):
                app.activate(options: [])
                finish(.done("Moved to “\(title.prefix(40))”"))
            case .failed: finish(.failed("The tab didn't respond"))
            case .missing(let count):
                if case .named(let name) = pick { finish(.failed("No open tab like “\(name)”")) }
                else { finish(.failed(count == 0 ? "No tabs found here" : "There are only \(count) tabs")) }
            }
        }
    }

    /// Looks for an open tab before opening a new one. Calls back with its title, or nil.
    private func goToOpenTab(_ name: String, _ done: @escaping @MainActor (String?) -> Void) {
        guard let app = tabApp(for: .named(name)), ScreenReader.isBrowser(app.bundleIdentifier ?? "") else { done(nil); return }
        // "github dot com" should match a tab called GitHub.
        var spoken = name.replacingOccurrences(of: " dot ", with: ".")
        for ending in [".com", ".org", ".in", ".ai", ".io", ".net"] where spoken.hasSuffix(ending) { spoken.removeLast(ending.count) }
        ScreenReader.selectTab(.named(spoken), in: app, sure: true) { result in
            guard case .moved(let title) = result else { done(nil); return }
            app.activate(options: [])
            done(title)
        }
    }

    private func open(_ address: String, _ message: String, _ finish: @escaping @MainActor (Outcome) -> Void) {
        guard let url = URL(string: address), NSWorkspace.shared.open(url) else {
            finish(.failed("Could not open the page")); return
        }
        finish(.done(message))
    }
}
