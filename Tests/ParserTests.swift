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
        check("go to YouTube", [.goTo("youtube", address: "youtube.com")])
        check("go to github dot com", [.goTo("github dot com", address: "github.com")])
        check("go to Gmail", [.goTo("gmail", address: "mail.google.com")])
        check("go to hacker news", [.goTo("hacker news", address: nil)])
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

        for (said, rest) in [("Hand", ""), ("Hi, hand!", ""), ("hey hand", ""), ("High hand", ""), ("hi and", ""),
                             ("Hand, scroll down", "scroll down"), ("hi hand open Notes", "open Notes"),
                             ("so I was saying hi hand", ""), ("we can go now hi hand click Save", "click Save"),
                             ("hand type Hello There", "type Hello There")] {
            that(CommandParser.afterWakeWord(said) == rest, "wakes: \(said)")
        }
        for said in ["scroll down", "hand me the pen", "hands up everyone", "on the other hand", "give me a hand",
                     "hi and welcome", "handy", "and", "second hand", ""] {
            that(CommandParser.afterWakeWord(said) == nil, "stays asleep: \(said)")
        }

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

        // Listening for loudness: 0.1 second pieces
        var gate = VoiceGate()
        func play(_ level: Double, _ seconds: Double) -> Int { (0..<Int((seconds * 10).rounded())).filter { _ in gate.hear(level, seconds: 0.1) }.count }
        that(play(0.0006, 30) == 0 && !gate.isOpen, "a quiet room never starts recognition")
        that(play(0.004, 0.1) == 1 && gate.isOpen, "a soft voice opens it at once")
        that(play(0.0006, 1.5) == 0 && gate.isOpen, "a pause keeps it open")
        that(play(0.0006, 1) == 1 && !gate.isOpen, "silence closes it")
        _ = play(0.01, 40)
        that(play(0.01, 5) == 0 && !gate.isOpen, "a steady fan becomes the new silence")
        that(play(0.05, 0.1) == 1 && gate.isOpen, "a voice over the fan opens it")
        _ = play(0.0006, 4)
        that(play(0.004, 0.1) == 1, "and works again once the fan stops")
        gate = VoiceGate(); _ = play(0.0006, 10)
        var closed = 0
        for _ in 0..<30 { closed += play(0.03, 0.4); closed += play(0.002, 0.3) }
        that(closed == 1 && gate.isOpen, "twenty seconds of talking stays open")

        check("check for updates", [.update])

        // Asking an AI
        for (said, assistant, isNew, picture, question) in [
            ("ask Claude what does this error mean?", Ask.Assistant.claude, true, Ask.Picture.screen, "what does this error mean?"),
            ("Ask ChatGPT to summarize this", .chatgpt, true, .screen, "summarize this"), ("ask chat GPT what is this", .chatgpt, true, .screen, "what is this"),
            ("ask cloud what is this", .claude, true, .screen, "what is this"),
            ("ask Gemini in the old chat why is it red", .gemini, false, .screen, "why is it red"),
            ("in a new session ask GPT how to fix this", .chatgpt, true, .screen, "how to fix this"),
            ("in the same session ask Claude and then what", .claude, false, .screen, "and then what"),
            ("ask Claude how do I fix this in the old chat", .claude, false, .screen, "how do I fix this"),
            ("take a screenshot and ask Claude in old session is this right", .claude, false, .screen, "is this right"),
            ("take a screenshot of this window and ask GPT is it safe", .chatgpt, true, .window, "is it safe"),
            ("ask Claude what is in this window", .claude, true, .window, "what is in this window"),
            ("select an area and ask Gemini what is it", .gemini, true, .selection, "what is it"),
            ("ask Claude without a screenshot who won the match", .claude, true, .none, "who won the match"),
            ("ask GPT to open it then close it", .chatgpt, true, .screen, "open it then close it"),
            ("ask Claude", .claude, true, .screen, ""), ("ask Claude in the old chat", .claude, false, .screen, "")] {
            check(said, [.ask(Ask(assistant: assistant, isNew: isNew, picture: picture, question: question))])
        }
        check("open Notes then ask Claude what is this", [.openApp("notes"), .ask(Ask(assistant: .claude, question: "what is this"))])
        for talk in ["I will ask Claude tomorrow", "ask him what he wants", "you should ask GPT", "ask"] { check(talk, nil) }
        that(CommandParser.afterWakeWord("hand ask Claude what is this") == "ask Claude what is this", "wake and ask in one go")
        that(Ask.Assistant.claude.isChat(URL(string: "https://claude.ai/chat/abc-1")!) && !Ask.Assistant.claude.isChat(URL(string: "https://claude.ai/new")!), "Claude chat address")
        that(Ask.Assistant.chatgpt.isChat(URL(string: "https://chatgpt.com/c/abc")!) && !Ask.Assistant.chatgpt.isChat(URL(string: "https://chatgpt.com/")!), "ChatGPT chat address")
        that(Ask.Assistant.gemini.isChat(URL(string: "https://gemini.google.com/app/1a2b")!) && !Ask.Assistant.gemini.isChat(URL(string: "https://gemini.google.com/app")!), "Gemini chat address")
        that(!Ask.Assistant.claude.owns(URL(string: "https://claude.ai.evil.com/chat/a")!) && !Ask.Assistant.claude.owns(URL(string: "http://claude.ai/new")!), "look-alike address refused")
        that(Ask(assistant: .claude).target != Ask(assistant: .claude, picture: .none).target && Ask(assistant: .claude).target != Ask(assistant: .gemini).target, "pictures and assistants are allowed separately")

        // Copied items and reminders
        for (said, pick) in [("paste the last copied item", CopiedPick.recent(1)), ("paste recent item", .recent(1)), ("paste second last item", .recent(2)), ("paste the previous one", .recent(2)),
                             ("paste 3", .recent(3)), ("paste number three", .recent(3)), ("paste the 4th item", .recent(4)), ("paste item one", .recent(1)),
                             ("paste important", .important(1)), ("paste important 2", .important(2)), ("paste the invoice link", .named("invoice link"))] { check(said, [.paste(pick)]) }
        check("paste", [.key(KeyCombo(key: "v", mods: .command), 1)])
        check("paste it here", [.key(KeyCombo(key: "v", mods: .command), 1)])
        check("mark this important", [.mark(.recent(1), true)])
        check("Mark the last copied item as important.", [.mark(.recent(1), true)])
        check("mark number 2 as important", [.mark(.recent(2), true)])
        check("mark this not important", [.mark(.recent(1), false)])
        check("mark my words", nil)
        check("show copied items", [.showCopied(important: false)])
        let twenty = When(minutes: 20)
        check("remind me about this in 20 minutes", [.remind(Remind(what: .copied(.recent(1)), when: twenty))])
        check("remind me in 20 minutes about this", [.remind(Remind(what: .copied(.recent(1)), when: twenty))])
        check("set a reminder for the same at 5", [.remind(Remind(what: .copied(.recent(1)), when: When(hour: 5)))])
        check("remind me about the second item tomorrow", [.remind(Remind(what: .copied(.recent(2)), when: When(day: .tomorrow)))])
        check("Remind me to call Rahul at 5:30 p.m.", [.remind(Remind(what: .text("call Rahul"), when: When(hour: 5, minute: 30, isAfternoon: true)))])
        check("remind me at 5 to call Rahul", [.remind(Remind(what: .text("call Rahul"), when: When(hour: 5)))])
        check("remind me to book the 5 star hotel", [.remind(Remind(what: .text("book the 5 star hotel"), when: nil))])
        check("remind me about this", [.remind(Remind(what: .copied(.recent(1)), when: nil))])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        let sunday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 12, minute: 30))!
        func time(_ said: String, from now: Date? = nil) -> String {
            guard let found = When.parse(said.split(separator: " ").map { CommandParser.clean(String($0)) }), let date = found.when.date(from: now ?? sunday, calendar: calendar) else { return "none" }
            let c = calendar.dateComponents([.day, .hour, .minute], from: date)
            return "\(c.day!) \(c.hour!):\(c.minute! < 10 ? "0" : "")\(c.minute!)"
        }
        for (said, expected) in [("at 5", "27 17:00"), ("at 1", "27 13:00"), ("at 9", "27 21:00"), ("at 11 am", "28 11:00"), ("5:30 pm", "27 17:30"), ("5pm", "27 17:00"), ("at 6 30", "27 18:30"),
                                 ("at five", "27 17:00"), ("tomorrow", "28 9:00"), ("tomorrow at 5", "28 17:00"), ("tomorrow at 9", "28 9:00"), ("tomorrow morning at 6", "28 6:00"),
                                 ("this evening", "27 18:00"), ("tonight", "27 21:00"), ("tomorrow evening", "28 18:00"), ("on Monday", "28 9:00"), ("on Sunday at 10", "3 10:00"), ("next friday at 4:15 pm", "1 16:15"),
                                 ("in an hour", "27 13:30"), ("in half an hour", "27 13:00"), ("in 2 hours", "27 14:30"), ("in one hour and 15 minutes", "27 13:45"), ("in 3 days", "30 12:30"),
                                 ("at 18:45", "27 18:45"), ("at noon", "28 12:00"), ("today at 8 am", "none"), ("at 12", "28 12:00")] {
            that(time(said) == expected, "time: \(said) gives \(time(said)), not \(expected)")
        }
        let late = calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 23, minute: 0))!
        that(time("at 5", from: late) == "28 17:00", "at 5, said at night, is not 5 in the morning: \(time("at 5", from: late))")
        // Reminders by day
        check("show my reminders", [.showReminders])
        check("remind me to submit the assignment today", [.remind(Remind(what: .text("submit the assignment"), when: When(day: .today)))])
        that(When(day: .today).isAllToday && !When(day: .today, hour: 5).isAllToday && !When(day: .tomorrow).isAllToday, "today without a time")
        func moment(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 12, year: Int = 2026) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))! }
        let agenda = Agenda.sections([
            AgendaItem(id: "a", title: "Book flight", date: moment(27, 18)), AgendaItem(id: "b", title: "Submit assignment", date: moment(27), hasTime: false),
            AgendaItem(id: "c", title: "Meeting", date: moment(27, 12), isMeeting: true), AgendaItem(id: "d", title: "Pay rent", date: moment(25, 9, 5)),
            AgendaItem(id: "e", title: "X", date: moment(28, 23, 59)), AgendaItem(id: "f", title: "Y", date: moment(28), hasTime: false), AgendaItem(id: "g", title: "Z", date: moment(28, 8), isDone: true),
            AgendaItem(id: "h", title: "Some day", date: nil, hasTime: false), AgendaItem(id: "i", title: "Far", date: moment(2, 10, month: 9, year: 2027)), AgendaItem(id: "j", title: "Soon", date: moment(2, 10, month: 1, year: 2027))
        ], now: sunday, calendar: calendar)
        that(agenda.map { $0.title(isOpen: false) } == ["Today, 27 Dec (3)", "Late (1)", "28 Dec (2)", "2 Jan (1)", "2 Sep 2027 (1)", "No date (1)"], "days: \(agenda.map { $0.title(isOpen: false) })")
        that(agenda[0].title(isOpen: true) == "Today, 27 Dec", "an open day has no count")
        that(agenda[0].items.map { $0.line(calendar: calendar) } == ["📅 Meeting @ 12 PM", "Book flight @ 6 PM", "Submit assignment"], "today: \(agenda[0].items.map { $0.line(calendar: calendar) })")
        that(agenda[1].items[0].line(isLate: true, calendar: calendar) == "Pay rent, 25 Dec @ 9:05 AM", "late items show their day")
        that(Agenda.sections([], now: sunday, calendar: calendar).map(\.name) == ["Today, 27 Dec"], "today is always there")
        that(Agenda.time(moment(1, 0, 30), calendar) == "12:30 AM", "midnight")
        let copies = CopiedStore(settings: defaults)
        for text in ["one", "https://x.y/invoice/7", "three", "one", "  "] { copies.add(text) }
        that(copies.items.map(\.text) == ["one", "three", "https://x.y/invoice/7"], "newest first, no repeats, no blanks")
        that(copies.find(.named("invoice"))?.text == "https://x.y/invoice/7" && copies.find(.recent(2))?.text == "three" && copies.find(.recent(9)) == nil, "finding copies")
        copies.mark(copies.items[2], important: true)
        for n in 0..<50 { copies.add("item \(n)") }
        that(copies.items.count == CopiedStore.limit + 1 && copies.find(.important(1))?.text == "https://x.y/invoice/7", "important items are never pushed out")
        that(CopiedStore(settings: defaults).items.map(\.text) == ["https://x.y/invoice/7"], "only important items are saved")
        copies.clear()
        that(copies.items.count == 1, "clearing keeps important items")
        copies.remove(copies.items[0])
        that(CopiedStore(settings: defaults).items.isEmpty, "removed for good")

        // Answers
        let page = "Chats\nWhat is this error\nNew chat\nWhat is this\nerror?\n12:21 PM\nEdit\nClaude responded:\nA file is missing.\n\nRun npm install.\nCopy\nRetry\nClaude is AI and can make mistakes. Please double-check responses."
        that(Ask.answer(in: page, to: "what is this error?") == "A file is missing.\nRun npm install.", "answer found: \(Ask.answer(in: page, to: "what is this error?") ?? "nil")")
        that(Ask.answer(in: "What is this error?\nThinking…", to: "what is this error") == nil, "no answer yet")
        that(Ask.answer(in: "Something else", to: "what is this error") == nil, "question not on the page")
        that(Ask.spoken("## Fix\n- Run **npm install**\n- See [the docs](https://x.y)\n```\ncode\n```") == "Fix. Run npm install. See the docs. There is some code here, shown in the window.", "spoken: \(Ask.spoken("## Fix\n- Run **npm install**\n- See [the docs](https://x.y)\n```\ncode\n```"))")
        let reply = ClaudeCode.parse(Data(#"{"type":"result","is_error":false,"result":"Hello","session_id":"abc"}"#.utf8))
        that(reply == ClaudeCode.Reply(text: "Hello", session: "abc", isError: false) && ClaudeCode.parse(Data("oops".utf8)) == nil, "Claude Code reply")
        let options = ClaudeCode.arguments(question: "why", picture: "/tmp/a.png", session: "abc")
        that(options[0] == "-p" && options[1].contains("/tmp/a.png") && options.suffix(2) == ["--resume", "abc"] && options.contains("dontAsk"), "Claude Code options")
        check("quit hand", [.quitHand])
        check("show hand", [.showHand])
        check("quit app", [.key(KeyCombo(key: "q", mods: .command), 1)])

        // Tabs
        for (said, pick) in [("go to the third tab", TabPick.number(3)), ("tab 4", .number(4)), ("go to tab number 12", .number(12)), ("open 2nd tab", .number(2)),
                             ("go to tab two", .number(2)), ("switch to the 15th tab", .number(15)), ("first tab", .number(1)),
                             ("last tab", .fromEnd(1)), ("go to the last tab", .fromEnd(1)), ("last 4th tab", .fromEnd(4)), ("go to 4th last tab", .fromEnd(4)),
                             ("second to last tab", .fromEnd(2)), ("fourth tab from the end", .fromEnd(4)), ("go to last fourth tab", .fromEnd(4)),
                             ("go to the Gmail tab", .named("gmail")), ("switch to pull requests tab", .named("pull requests")), ("open tab github", .named("github"))] {
            check(said, [.tab(pick)])
        }
        check("next tab", [.key(KeyCombo(key: "tab", mods: .control), 1)])
        check("go to the next tab", [.key(KeyCombo(key: "tab", mods: .control), 1)])
        check("new tab", [.key(KeyCombo(key: "t", mods: .command), 1)])
        check("I closed that tab", nil)
        let tabs = ["Inbox (23) - jalaj@example.com - Gmail", "thejalaj/hand: Control your Mac with your voice", "YouTube", "Pull requests · acme/api", "Sprint board - Jira", "New Tab"]
        for (said, title) in [("gmail", 0), ("inbox", 0), ("hand", 1), ("you tube", 2), ("pull request", 3), ("the jeera board", 4), ("sprint", 4)] {
            that(TabPick.named(said).index(in: tabs) == title, "closest tab: \(said)")
        }
        that(TabPick.named("spotify").index(in: tabs) == nil, "no tab is close")
        that(TabPick.number(6).index(in: tabs) == 5 && TabPick.number(7).index(in: tabs) == nil && TabPick.number(1).index(in: []) == nil, "nth tab")
        that(TabPick.fromEnd(1).index(in: tabs) == 5 && TabPick.fromEnd(4).index(in: tabs) == 2 && TabPick.fromEnd(9).index(in: tabs) == nil, "nth from the end")

        // Games
        for (said, play) in [("let's play", Play.rockPaperScissors), ("Let’s play rock paper scissors", .rockPaperScissors), ("stone paper scissors", .rockPaperScissors),
                             ("voice racer", .racer), ("Simon says", .simon), ("play Simon says", .simon), ("let's draw", .draw), ("High five!", .highFive),
                             ("flip a coin", .coin), ("roll the dice", .dice), ("pick a number", .number(100)), ("pick a number between 1 and 10", .number(10)),
                             ("tell me a joke", .joke), ("another joke", .joke), ("be a butler", .personality(.butler)), ("be filmy", .personality(.filmy))] {
            check(said, [.play(play)])
        }
        check("play", [.media(.playPause, 1)])
        that(CommandParser.afterWakeWord("hand high five") == "high five", "wake and play in one go")
        struct Dice: RandomNumberGenerator { var state: UInt64 = 7; mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state ^ (state >> 29) } }
        var random = Dice()
        for a in Move.allCases { that(!a.beats(a) && Move.allCases.filter { a.beats($0) }.count == 1, "\(a) beats exactly one") }
        that(Move.parse("rock no paper") == .paper && Move.parse("Stone!") == .rock && Move.parse("hello") == nil, "moves")
        var match = RockPaperScissors()
        match.play(.rock, against: .scissors); match.play(.rock, against: .paper); match.play(.rock, against: .rock)
        that(match.you == 1 && match.hand == 1, "score")
        that(Racer.numbers(in: "3 7") == [3, 7] && Racer.numbers(in: "37") == [3, 7] && Racer.numbers(in: "three, for eight") == [3, 4, 8] && Racer.numbers(in: "hi 10") == [1], "racer numbers")
        var racer = Racer(using: &random)
        var steps = 0
        while !racer.isOver, steps < 100, let n = racer.live.keys.min() {
            that(Set(racer.live.values).count == racer.live.count && racer.live.count <= 5, "targets do not overlap")
            that(racer.say(n, using: &random) && racer.live[n] == nil, "cleared number does not come straight back"); steps += 1
        }
        that(steps == Racer.total && racer.live.isEmpty, "racer ends after \(Racer.total)")
        var simon = Simon(using: &random)
        that(simon.isSimon, "first round is fair")
        that(!simon.hear("something else", using: &random) && simon.score == 0, "other talk ignored")
        var traps = 0
        for _ in 0..<60 {
            if simon.isSimon { let w = simon.word; that(simon.hear("um \(w)", using: &random) && simon.word != w, "right answer") }
            else { traps += 1; simon.timeUp(using: &random) }
        }
        that(simon.ending == nil && simon.score == 60 && traps > 5 && simon.limit == 2.4, "perfect play never loses")
        while simon.isSimon { _ = simon.hear(simon.word, using: &random) }
        _ = simon.hear(simon.word, using: &random)
        that(simon.ending != nil, "trap caught")
        var board = Drawing()
        that(board.hear("draw a red circle") && board.items.last?.kind == .circle && board.items.last?.ink == .red, "red circle")
        that(board.hear("make it blue") && board.items.last?.ink == .blue, "recolor")
        that(board.hear("go left") && board.hear("go up") && board.items.count == 2, "one continuous line")
        that(board.hear("jump right a lot") && board.items.count == 2, "jump does not draw")
        that(board.hear("draw a cat") && board.items.last?.kind == .stamp("🐱"), "cat")
        that(!board.hear("what is this") && board.items.count == 3, "talk ignored")
        that(board.hear("undo") && board.items.count == 2 && board.hear("clear") && board.items.isEmpty, "undo and clear")
        for _ in 0..<50 { _ = board.hear("go left a lot") }
        that(board.pen.x >= 0, "pen stays on screen")
        var deck = JokeDeck(), told: [String] = []
        for _ in JokeDeck.all { told.append(deck.next(using: &random).setup) }
        that(Set(told).count == JokeDeck.all.count && told.count == 24, "every joke once")
        that(Play.isQuit("Stop.") && Play.isQuit("I'm done") && !Play.isQuit("stop sign"), "leaving a game")
        for who in Personality.allCases { for m in [Personality.Moment.hello, .done, .confused, .bye] { for t in 0..<5 { _ = who.line(m, turn: t) } } }
        that(Personality.filmy.reply("Pressed ⌘C", .done, turn: 0) == "Ho gaya, boss! Pressed ⌘C", "reply keeps the result")

        if CommandLine.arguments.contains("--scenes") { dump(match) }
        print(failures == 0 ? "All \(count) checks passed" : "\(failures) of \(count) checks failed")
        exit(failures == 0 ? 0 : 1)
    }

    /// Writes a few scenes as text, to preview layouts without a Mac.
    static func dump(_ match: RockPaperScissors) {
        var random = SystemRandomNumberGenerator()
        var board = Drawing()
        for line in ["draw a yellow star", "jump right a lot", "bigger", "draw a red heart", "jump left a lot", "jump left a lot", "make it green", "go down", "go right", "smaller", "jump up a lot", "draw a cat"] { _ = board.hear(line) }
        let scenes: [(Scene, Double)] = [
            (Scenes.highFive(), 0.9), (Scenes.rockPaperScissors(match), 1.8), (Scenes.racer(Racer(using: &random), startedAgo: 3, best: 21.4), 1),
            (Scenes.simon(Simon(using: &random)), 1), (Scenes.drawing(board), 1), (Scenes.joke(JokeDeck.all[17]), 3.6), (Scenes.dice(5), 2), (Scenes.coin(heads: true), 2)]
        for (scene, time) in scenes {
            print("SCENE \(scene.dim)")
            for m in scene.marks(CGSize(width: 1440, height: 900), time) {
                var kind = "", points = ""
                switch m.kind {
                case .text(let t): kind = "text"; points = t
                case .circle: kind = "circle"
                case .ring: kind = "ring"
                case .box: kind = "box"
                case .line(let p, let closed): kind = closed ? "closed" : "open"; points = p.map { "\($0.x),\($0.y)" }.joined(separator: " ")
                }
                print([kind, "\(m.at.x)", "\(m.at.y)", "\(m.size)", m.ink.rawValue, "\(m.alpha)", "\(m.turn)", points].joined(separator: "\t"))
            }
        }
    }
}
