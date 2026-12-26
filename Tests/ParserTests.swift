import Foundation

// Run with: bash test.sh
@main enum ParserTests {
    static var failures = 0, count = 0
    static func check(_ text: String, _ expected: [Command]?, overlay: Bool = false) {
        count += 1
        let got = CommandParser.parse(text, overlayShown: overlay)
        if got != expected { failures += 1; print("FAIL \"\(text)\"\n  expected \(String(describing: expected))\n  got      \(String(describing: got))") }
    }
    static func that(_ ok: Bool, _ what: String) { count += 1; if !ok { failures += 1; print("FAIL \(what)") } }

    static func main() {
        let enter = Command.key(KeyCombo(key: "return"), 1)
        check("Scroll down.", [.scroll(.down, 1)])
        check("scroll up a little", [.scroll(.up, 0.35)])
        check("scroll down a lot", [.scroll(.down, 2.5)])
        check("scroll down three times", [.scroll(.down, 3)])
        check("scroll down 5", [.scroll(.down, 5)])
        check("scroll down 9000", [.scroll(.down, 20)])
        check("keep scrolling down", [.autoScroll(.down)])
        check("start scrolling", [.autoScroll(.down)])
        check("Stop", [.stop])
        check("please scroll down", [.scroll(.down, 1)])
        check("scroll to the bottom", [.key(KeyCombo(key: "down", mods: .command), 1)])
        check("go to top", [.key(KeyCombo(key: "up", mods: .command), 1)])
        check("click", [.click(.left)])
        check("Double-click", [.click(.double)])
        check("write click", [.click(.right)])
        check("right click", [.click(.right)])
        check("click 12", [.clickNumber(12, .left)])
        check("click twenty one", [.clickNumber(21, .left)])
        check("click on number for", [.clickNumber(4, .left)])
        check("double click 7", [.clickNumber(7, .double)])
        check("click sign in", [.clickName("sign in", .left)])
        check("click on the Save button", [.clickName("save", .left)])
        check("right click Downloads", [.clickName("downloads", .right)])
        check("12", nil)
        check("12", [.pick(12)], overlay: true)
        check("Twelve", [.pick(12)], overlay: true)
        check("to", [.pick(2)], overlay: true)
        check("one hundred and five", [.pick(105)], overlay: true)
        check("show numbers", [.showNumbers])
        check("show the grid", [.showGrid])
        check("move mouse left 200", [.moveMouse(.left, 200)])
        check("move up a little", [.moveMouse(.up, 25)])
        check("type Hello, World!", [.type("Hello, World!")])
        check("type first this then that", [.type("first this then that")])
        check("type weather in Jaipur and press enter", [.type("weather in Jaipur"), enter])
        check("write click here for more", [.clickName("here for more", .right)])
        check("press command shift T", [.key(KeyCombo(key: "t", mods: [.command, .shift]), 1)])
        check("press enter", [enter])
        check("press down 3 times", [.key(KeyCombo(key: "down"), 3)])
        check("press tab twice", [.key(KeyCombo(key: "tab"), 2)])
        check("press F5", [.key(KeyCombo(key: "f5"), 1)])
        check("press banana", nil)
        check("copy", [.key(KeyCombo(key: "c", mods: .command), 1)])
        check("undo three times", [.key(KeyCombo(key: "z", mods: .command), 3)])
        check("new tab", [.key(KeyCombo(key: "t", mods: .command), 1)])
        check("open Google Chrome", [.openApp("google chrome")])
        check("switch to Slack", [.openApp("slack")])
        check("open github.com", [.website("github.com")])
        check("go to YouTube", [.website("youtube.com")])
        check("go to github dot com", [.website("github.com")])
        check("go to Gmail", [.website("mail.google.com")])
        check("go to hacker news", [.webSearch("hacker news")])
        check("go to sleep", [.sleep])
        check("search for flights to Hanoi", [.webSearch("flights to hanoi")])
        check("volume up", [.media(.volumeUp, 3)])
        check("new tab then type hello and press enter",
              [.key(KeyCombo(key: "t", mods: .command), 1), .type("hello"), enter])
        check("scroll down and then click save", [.scroll(.down, 1), .clickName("save", .left)])
        check("open notes then banana split", nil)
        // Ordinary talk must do nothing
        for talk in ["I think we should go home", "so what did he say about it", "the click rate went up",
                     "yeah stop doing that", "then", "and", "let's open it later", ""] { check(talk, nil) }

        that(CommandParser.stripWakeWord("Computer, scroll down") == "scroll down", "wake word")
        that(CommandParser.stripWakeWord("hey computer click") == "click", "hey wake word")
        that(CommandParser.stripWakeWord("scroll down") == nil, "no wake word")

        let apps = ["Google Chrome", "Google Drive", "Visual Studio Code", "WhatsApp", "Notes", "System Settings", "Calendar"]
        func app(_ s: String) -> String? { NameMatcher.best(s, in: apps).map { apps[$0] } }
        that(app("whats app") == "WhatsApp", "whats app")
        that(app("chrome") == "Google Chrome", "chrome")
        that(app("settings") == "System Settings", "settings")
        that(app("calender") == "Calendar", "misspelling")
        that(app("photoshop") == nil, "missing app")
        that(NameMatcher.best("save", in: ["Save As…", "Save", "Don't Save"]) == 1, "exact beats prefix")
        that(NameMatcher.best("late", in: ["Delete"]) == nil, "no match inside a word")

        // Permission
        func page(_ s: String?) -> AccessTarget { .page(s.flatMap { URL(string: $0) }, browserID: "chrome", browserName: "Chrome") }
        that(page("https://www.github.com/a") == page("https://github.com/b?c=d"), "pages of one site are one")
        that(page("https://github.com") != page("https://mail.google.com"), "sites are separate")
        that(page("https://github.com.evil.com") != page("https://github.com"), "look-alike host is separate")
        that(page("https://github.com") != .page(URL(string: "https://github.com"), browserID: "safari", browserName: "Safari"), "browsers are separate")
        that(page("chrome://newtab/") == .app(id: "chrome", name: "Chrome"), "new tab is the browser")
        that(PermissionAnswer.parse("Allow.") == .allow, "allow")
        that(PermissionAnswer.parse("Always allow") == .always, "always")
        that(PermissionAnswer.parse("Don’t allow") == .deny, "deny with curly apostrophe")
        for talk in ["yes", "okay", "do they allow dogs", "allow me to explain", "scroll down", ""] {
            that(PermissionAnswer.parse(talk) == nil, "not an answer: \(talk)")
        }
        let suite = "hand.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let store = PermissionStore(settings: defaults)
        let git = page("https://github.com"), mail = page("https://mail.google.com"), unknown = page(nil)
        that(!store.isAllowed(git), "nothing allowed at first")
        store.record(.deny, for: git)
        that(!store.isAllowed(git), "deny grants nothing")
        store.record(.allow, for: git)
        that(store.isAllowed(git) && store.isAllowed(git) && !store.isAllowed(mail), "allow covers one site")
        that(!PermissionStore(settings: defaults).isAllowed(git), "allow ends with the session")
        store.record(.always, for: mail)
        that(PermissionStore(settings: defaults).isAllowed(mail), "always is remembered")
        store.record(.always, for: unknown)
        that(store.isAllowed(unknown) && !store.isAllowed(unknown), "unknown page: one command only")
        store.forget(mail.key)
        that(!store.isAllowed(mail), "forget one")
        store.forgetAll()
        that(!store.isAllowed(git), "forget all")

        // Routines
        let days = RoutineStore(settings: defaults)
        that(days.all.count == 3 && days.all.allSatisfy { $0.steps.allSatisfy { !$0.enabled } }, "nothing ticked at first")
        that(RoutineStep.website(" gmail.com ")?.value == "https://gmail.com", "website gets https")
        that(RoutineStep.website("https://a.atlassian.net/board/1?x=2")?.value == "https://a.atlassian.net/board/1?x=2", "full address kept")
        for bad in ["", "hello", "two words.com", "file:///etc/x.y", "javascript://a.b", ".com"] {
            that(RoutineStep.website(bad) == nil, "not a website: \(bad)")
        }
        days.save([], for: "start")
        that(days.steps("start").isEmpty, "an emptied list stays empty")
        let notes = RoutineStep(action: .openApp, value: "notes", name: "Notes")
        days.add(notes, to: "start"); days.add(notes, to: "start")
        that(RoutineStore(settings: defaults).steps("start") == [notes], "saved, no duplicates")
        store.record(.always, for: days.target("start"))
        that(store.isAllowed(days.target("start")), "routine allowed")
        days.add(RoutineStep(action: .openApp, value: "mail", name: "Mail"), to: "start")
        that(!store.isAllowed(days.target("start")), "edited routine asks again")
        store.record(.always, for: days.target("start"))
        that(store.always.count == 1, "old routine permission replaced")
        // The user's own phrases
        days.onChange = { CommandParser.userPhrases = days.phrases }
        let mine = days.create()
        that(days.rename(mine.id, to: "  Focus time! ") == nil && days.routine(mine.id)?.phrase == "Focus time!", "phrase saved")
        check("focus time", [.routine(mine.id)])
        check("Okay, focus time please.", [.routine(mine.id)])
        check("focus time then scroll down", [.routine(mine.id), .scroll(.down, 1)])
        check("it is focus time for me", nil)
        check("Start my day", [.routine("start")])
        check("close everything", [.routine("everything")])
        that(CommandParser.settleDelay("focus time", overlayShown: false, dictating: false) < 1, "own phrase runs promptly")
        that(days.rename(mine.id, to: "Start work") == nil, "may replace a guess at an app name")
        check("start work", [.routine(mine.id)])
        check("focus time", nil)
        that(days.rename(mine.id, to: "start the work") == nil, "editing a phrase does not clash with itself")
        for bad in ["", "work", "please work", "scroll down", "wake up", "stop listening", "don't allow", "start my day",
                    "new tab then copy", "type my name", "press enter", "click save"] {
            that(days.rename(mine.id, to: bad) != nil, "phrase refused: \(bad)")
        }
        that(days.create().phrase != days.create().phrase, "new phrases differ")
        days.delete(mine.id)
        check("start work", [.openApp("work")])
        that(RoutineStore(settings: defaults).routine(mine.id) == nil, "deleted for good")
        CommandParser.userPhrases = [:]
        that(QuitPlan.kept([RoutineStep(action: .keepApp, value: "chrome"), RoutineStep(action: .keepApp, value: "x", enabled: false)]) == ["chrome"], "kept apps")
        func quits(_ steps: [RoutineStep]) -> [String] {
            QuitPlan.appsToQuit(steps, running: ["slack", "chrome", "notes", "com.apple.finder", "local.hand.voicecontrol"])
        }
        let all = RoutineStep(action: .quitOthers), quitSlack = RoutineStep(action: .quitApp, value: "slack")
        let keepChrome = RoutineStep(action: .keepApp, value: "chrome")
        that(quits([quitSlack]) == ["slack"], "quit one")
        that(quits([all]) == ["slack", "chrome", "notes"], "quit all spares Finder and Hand")
        that(quits([all, keepChrome]) == ["slack", "notes"], "never quit wins over quit all")
        that(quits([RoutineStep(action: .quitApp, value: "chrome"), keepChrome]) == [], "never quit wins over quit")
        that(quits([all, notes]) == ["slack", "chrome"], "apps the routine opens stay")
        that(quits([RoutineStep(action: .quitOthers, enabled: false)]) == [], "unticked does nothing")
        defaults.removePersistentDomain(forName: suite)

        print(failures == 0 ? "All \(count) checks passed" : "\(failures) of \(count) checks failed")
        exit(failures == 0 ? 0 : 1)
    }
}
