import Foundation

// Turns a spoken sentence into commands. Pure logic: no macOS APIs, so it is easy to test.
// To add a phrase of your own, see `phraseKeys` and `parseOne`.

enum Direction: String { case up, down, left, right }
enum ClickKind: Equatable { case left, double, right }
enum MediaKey: Equatable { case volumeUp, volumeDown, mute, playPause, next, previous }

struct Modifiers: OptionSet, Equatable {
    let rawValue: Int
    static let command = Modifiers(rawValue: 1)
    static let shift = Modifiers(rawValue: 2)
    static let option = Modifiers(rawValue: 4)
    static let control = Modifiers(rawValue: 8)
}

struct KeyCombo: Equatable {
    var key: String
    var mods: Modifiers = []
}

enum Command: Equatable {
    case scroll(Direction, Double)
    case autoScroll(Direction), faster, slower, stop
    case click(ClickKind), clickNumber(Int, ClickKind), clickName(String, ClickKind)
    case moveMouse(Direction, Int), holdMouse, releaseMouse
    case showNumbers, showGrid, hideOverlay, pick(Int)
    case type(String), key(KeyCombo, Int)
    case openApp(String), website(String), webSearch(String)
    case tab(TabPick)
    /// "Go to X": an open tab if one matches, otherwise the website, or a search if there is no address.
    case goTo(String, address: String?)
    case media(MediaKey, Int)
    case dictation(Bool), scratchThat
    case sleep, wake, help, update, showHand, quitHand
    case routine(String) // the routine's id
    case play(Play)
    case ask(Ask)
    case paste(CopiedPick), mark(CopiedPick, Bool), showCopied(important: Bool)
    case showReminders
    case remind(Remind)
}

enum CommandParser {

    // MARK: Public

    /// Commands in a sentence, or nil if any part is not understood.
    /// `overlayShown`: a bare number ("twelve") only counts while numbers or the grid are on screen.
    static func parse(_ text: String, overlayShown: Bool = false) -> [Command]? {
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return nil }

        // Free text must not be cut at the word "then", so handle it first.
        if let typed = parseTyping(words) { return typed }
        if let ask = Ask.parse(words) { return [.ask(ask)] }
        if let copied = CopiedCommand.parse(words) { return [copied] }

        var result: [Command] = []
        var part: [String] = []
        func flush() -> Bool {
            while let last = part.last, clean(last) == "and" { part.removeLast() }
            guard !part.isEmpty else { return true }
            guard let command = parseOne(part, overlayShown: overlayShown) else { return false }
            result.append(command)
            part = []
            return true
        }
        for (i, word) in words.enumerated() {
            if clean(word) == "then" {
                guard flush() else { return nil }
                let rest = Array(words[(i + 1)...])
                if let typed = parseTyping(rest) { return result + typed }
                if let ask = Ask.parse(rest) { return result + [.ask(ask)] }
                if let copied = CopiedCommand.parse(rest) { return result + [copied] }
            } else {
                part.append(word)
            }
        }
        guard flush(), !result.isEmpty else { return nil }
        return result
    }

    /// What follows the wake word: "" if nothing does, nil if it was not said.
    /// "Hi hand" counts anywhere in a sentence. Plain "hand" is an ordinary word, so it counts only
    /// on its own or straight before a command: "hand, scroll down" but not "hand me the pen".
    static func afterWakeWord(_ text: String) -> String? {
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let cleaned = words.map(clean)
        let names: Set<String> = ["hand", "hands"]
        let greetings: Set<String> = ["hi", "hey", "hello", "high", "ok", "okay"]
        if words.count > 1 {
            for i in stride(from: words.count - 1, to: 0, by: -1) where names.contains(cleaned[i]) && greetings.contains(cleaned[i - 1]) {
                return words[(i + 1)...].joined(separator: " ")
            }
        }
        // What speech recognition sometimes writes for "hi hand".
        if ["hi and", "hey and", "high and", "hi end"].contains(cleaned.joined(separator: " ")) { return "" }
        guard let first = cleaned.first, names.contains(first) else { return nil }
        let rest = words.dropFirst().joined(separator: " ")
        return rest.isEmpty || parse(rest) != nil ? rest : nil
    }

    /// How long to wait after the last heard word before acting.
    /// Short for complete commands, longer where more words may follow.
    static func settleDelay(_ text: String, overlayShown: Bool, dictating: Bool) -> Double {
        if dictating { return 1.0 }
        guard let commands = parse(text, overlayShown: overlayShown), let last = commands.last else { return 1.3 }
        switch last {
        case .stop: return 0.15
        case .scroll, .autoScroll, .faster, .slower, .media, .showNumbers, .showGrid, .hideOverlay: return 0.45
        case .play(.number): return 1.0 // "pick a number" may go on: "between 1 and 10"
        case .key, .click, .clickNumber, .pick: return 0.6
        case .type, .webSearch: return 1.3
        case .remind: return 1.4 // the time often comes last
        case .ask: return 1.8 // people pause while thinking of a question
        default: return 0.8
        }
    }

    // MARK: Words and numbers

    static func clean(_ word: String) -> String {
        let trimmed = word.lowercased().replacingOccurrences(of: "’", with: "'")
        return trimmed.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:\"“”"))
    }

    private static let units: [String: Int] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
        "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14,
        "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19]
    private static let tens: [String: Int] = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
    // What speech recognition often writes instead of a digit.
    private static let soundalikes: [String: Int] = ["won": 1, "to": 2, "too": 2, "for": 4, "ate": 8]

    /// "12", "twelve", "twenty one", "one hundred and five".
    static func number(_ words: [String], loose: Bool = false) -> Int? {
        guard !words.isEmpty else { return nil }
        if words.count == 1 {
            if let n = Int(words[0]) { return n >= 0 && n <= 9999 ? n : nil }
            if loose, let n = soundalikes[words[0]] { return n }
        }
        var total = 0, current = 0, lastWasTen = false, seen = false
        for word in words {
            if word == "and", seen { continue }
            if word == "hundred" {
                guard current <= 9 else { return nil }
                total += max(current, 1) * 100; current = 0; lastWasTen = false
            } else if let t = tens[word], current == 0 {
                current = t; lastWasTen = true
            } else if let u = units[word], current == 0 || (lastWasTen && u > 0 && u < 10) {
                if seen && current == 0 && total == 0 { return nil }
                current += u; lastWasTen = false
            } else { return nil }
            seen = true
        }
        return total + current
    }

    /// Removes "3 times" / "twice" from the end and returns the count.
    private static func takeCount(_ words: inout [String]) -> Int? {
        if words.last == "twice" { words.removeLast(); return 2 }
        if words.last == "once" { words.removeLast(); return 1 }
        if words.last == "thrice" { words.removeLast(); return 3 }
        guard words.last == "times" || words.last == "time" else { return nil }
        for length in stride(from: min(3, words.count - 1), through: 1, by: -1) {
            let slice = Array(words[(words.count - 1 - length)..<(words.count - 1)])
            if let n = number(slice, loose: true) {
                words.removeLast(length + 1)
                return n
            }
        }
        return nil
    }

    // MARK: Typing

    private static func parseTyping(_ words: [String]) -> [Command]? {
        guard let first = words.first, words.count > 1, ["type", "write"].contains(clean(first)) else { return nil }
        // Speech recognition often hears "right click" as "write click".
        if clean(first) == "write", clean(words[1]) == "click" { return nil }
        var rest = Array(words.dropFirst())
        var pressEnter = false
        let lowered = rest.map(clean)
        for ending in [["and", "then", "press", "enter"], ["and", "press", "enter"], ["then", "press", "enter"],
                       ["and", "press", "return"], ["then", "press", "return"], ["and", "hit", "enter"], ["press", "enter"]]
        where lowered.count > ending.count && Array(lowered.suffix(ending.count)) == ending {
            rest.removeLast(ending.count)
            pressEnter = true
            break
        }
        let text = rest.joined(separator: " ")
        return pressEnter ? [.type(text), .key(KeyCombo(key: "return"), 1)] : [.type(text)]
    }

    // MARK: One command

    /// Fixed phrases that press a keyboard shortcut.
    static let phraseKeys: [String: KeyCombo] = [
        "copy": KeyCombo(key: "c", mods: .command), "paste": KeyCombo(key: "v", mods: .command),
        "cut": KeyCombo(key: "x", mods: .command), "undo": KeyCombo(key: "z", mods: .command),
        "redo": KeyCombo(key: "z", mods: [.command, .shift]), "select all": KeyCombo(key: "a", mods: .command),
        "save": KeyCombo(key: "s", mods: .command), "save file": KeyCombo(key: "s", mods: .command),
        "find": KeyCombo(key: "f", mods: .command), "print": KeyCombo(key: "p", mods: .command),
        "new tab": KeyCombo(key: "t", mods: .command), "open new tab": KeyCombo(key: "t", mods: .command),
        "close tab": KeyCombo(key: "w", mods: .command), "reopen tab": KeyCombo(key: "t", mods: [.command, .shift]),
        "next tab": KeyCombo(key: "tab", mods: .control), "previous tab": KeyCombo(key: "tab", mods: [.control, .shift]),
        "go to next tab": KeyCombo(key: "tab", mods: .control), "go to previous tab": KeyCombo(key: "tab", mods: [.control, .shift]),
        "switch tab": KeyCombo(key: "tab", mods: .control),
        "new window": KeyCombo(key: "n", mods: .command), "close window": KeyCombo(key: "w", mods: .command),
        "minimize": KeyCombo(key: "m", mods: .command), "minimise": KeyCombo(key: "m", mods: .command),
        "minimize window": KeyCombo(key: "m", mods: .command), "minimise window": KeyCombo(key: "m", mods: .command),
        "hide app": KeyCombo(key: "h", mods: .command), "quit app": KeyCombo(key: "q", mods: .command),
        "full screen": KeyCombo(key: "f", mods: [.command, .control]),
        "refresh": KeyCombo(key: "r", mods: .command), "reload": KeyCombo(key: "r", mods: .command),
        "refresh page": KeyCombo(key: "r", mods: .command), "reload page": KeyCombo(key: "r", mods: .command),
        "go back": KeyCombo(key: "[", mods: .command), "back": KeyCombo(key: "[", mods: .command),
        "go forward": KeyCombo(key: "]", mods: .command), "forward": KeyCombo(key: "]", mods: .command),
        "zoom in": KeyCombo(key: "=", mods: .command), "zoom out": KeyCombo(key: "-", mods: .command),
        "address bar": KeyCombo(key: "l", mods: .command), "spotlight": KeyCombo(key: "space", mods: .command),
        "switch app": KeyCombo(key: "tab", mods: .command), "switch window": KeyCombo(key: "`", mods: .command),
        "mission control": KeyCombo(key: "up", mods: .control),
        "screenshot": KeyCombo(key: "3", mods: [.command, .shift]),
        "take screenshot": KeyCombo(key: "3", mods: [.command, .shift]),
        "enter": KeyCombo(key: "return"), "escape": KeyCombo(key: "escape"), "cancel": KeyCombo(key: "escape"),
        "tab": KeyCombo(key: "tab"), "backspace": KeyCombo(key: "delete"), "new line": KeyCombo(key: "return"),
        "page up": KeyCombo(key: "pageup"), "page down": KeyCombo(key: "pagedown"),
        "delete word": KeyCombo(key: "delete", mods: .option), "delete line": KeyCombo(key: "delete", mods: .command)]

    private static let fixed: [String: Command] = [
        "stop": .stop, "stop scrolling": .stop, "faster": .faster, "scroll faster": .faster,
        "slower": .slower, "scroll slower": .slower,
        "show numbers": .showNumbers, "show number": .showNumbers, "numbers": .showNumbers, "show labels": .showNumbers,
        "show grid": .showGrid, "grid": .showGrid, "show great": .showGrid,
        "hide numbers": .hideOverlay, "hide grid": .hideOverlay, "hide": .hideOverlay,
        "hold mouse": .holdMouse, "mouse down": .holdMouse, "start drag": .holdMouse,
        "release mouse": .releaseMouse, "mouse up": .releaseMouse, "drop": .releaseMouse, "end drag": .releaseMouse,
        "start dictation": .dictation(true), "start typing": .dictation(true), "dictation mode": .dictation(true),
        "stop dictation": .dictation(false), "stop typing": .dictation(false), "scratch that": .scratchThat,
        "stop listening": .sleep, "go to sleep": .sleep, "sleep": .sleep,
        "wake up": .wake, "start listening": .wake,
        "check for updates": .update, "check for update": .update, "update hand": .update, "update yourself": .update,
        "show hand": .showHand, "open hand": .showHand, "show yourself": .showHand,
        "quit hand": .quitHand, "close hand": .quitHand, "exit hand": .quitHand,
        "show my reminders": .showReminders, "show reminders": .showReminders, "show my day": .showReminders, "open my reminders": .showReminders,
        "show copied items": .showCopied(important: false), "show copied": .showCopied(important: false), "show clipboard": .showCopied(important: false),
        "clipboard history": .showCopied(important: false), "show clipboard history": .showCopied(important: false),
        "show important items": .showCopied(important: true), "show important": .showCopied(important: true),
        "help": .help, "show commands": .help, "what can i say": .help,
        "volume up": .media(.volumeUp, 3), "louder": .media(.volumeUp, 3), "increase volume": .media(.volumeUp, 3),
        "volume down": .media(.volumeDown, 3), "quieter": .media(.volumeDown, 3), "decrease volume": .media(.volumeDown, 3),
        "mute": .media(.mute, 1), "unmute": .media(.mute, 1),
        "play": .media(.playPause, 1), "pause": .media(.playPause, 1), "play music": .media(.playPause, 1),
        "next song": .media(.next, 1), "next track": .media(.next, 1),
        "previous song": .media(.previous, 1), "previous track": .media(.previous, 1)]

    // MARK: The user's own phrases

    /// Spoken form of each phrase to the id of its routine. Checked before the built-in commands.
    static var userPhrases: [String: String] = [:]
    private static let articles: Set<String> = ["the", "a", "this"]

    /// The part of a phrase that matters: no capitals, punctuation, "please" or "the".
    static func spokenForm(_ phrase: String) -> String {
        trimmed(phrase.split(whereSeparator: { $0.isWhitespace }).map(String.init))
            .filter { !articles.contains($0) }.joined(separator: " ")
    }

    /// True if a phrase already means something. Opening an app or page is a catch-all
    /// ("start work" would look for an app called Work), so a user's phrase may replace that.
    static func isBuiltIn(_ phrase: String) -> Bool {
        let saved = userPhrases
        userPhrases = [:]
        defer { userPhrases = saved }
        guard let commands = parse(phrase) else { return false }
        switch commands.first {
        case .openApp, .website, .webSearch, .goTo: return false
        default: return true
        }
    }

    private static func trimmed(_ raw: [String]) -> [String] {
        var w = raw.flatMap { clean($0).split(separator: "-").map(String.init) }.filter { !$0.isEmpty }
        // Politeness and filler
        while let first = w.first, w.count > 1, ["please", "um", "uh", "okay", "ok", "now"].contains(first) { w.removeFirst() }
        while let last = w.last, w.count > 1, ["please", "now"].contains(last) { w.removeLast() }
        return w
    }

    private static func parseOne(_ raw: [String], overlayShown: Bool) -> Command? {
        let w = trimmed(raw)
        guard !w.isEmpty else { return nil }

        if overlayShown, let n = number(w, loose: true) { return .pick(n) }

        let phrase = w.filter { !articles.contains($0) }.joined(separator: " ")
        if let id = userPhrases[phrase] { return .routine(id) }
        if let command = fixed[phrase] { return command }
        if let play = Play.parse(phrase) { return .play(play) }
        if let combo = phraseKeys[phrase] { return .key(combo, 1) }

        var counted = w
        if let n = takeCount(&counted), let combo = phraseKeys[counted.joined(separator: " ")] {
            return .key(combo, min(max(n, 1), 50))
        }

        if let pick = TabPick.parse(w) { return .tab(pick) }
        return parseScroll(w) ?? parseClick(w) ?? parseMove(w) ?? parsePress(w) ?? parseOpen(w)
    }

    private static func parseScroll(_ input: [String]) -> Command? {
        var w = input
        if w == ["go", "to", "top"] || w == ["go", "to", "the", "top"] || w == ["scroll", "to", "top"] || w == ["scroll", "to", "the", "top"] {
            return .key(KeyCombo(key: "up", mods: .command), 1)
        }
        if w.last == "bottom", ["go", "scroll"].contains(w[0]), w.count <= 4 {
            return .key(KeyCombo(key: "down", mods: .command), 1)
        }
        var continuous = false
        if w.count > 1, ["keep", "start"].contains(w[0]), w[1] == "scrolling" { continuous = true; w.removeFirst() }
        guard ["scroll", "scrolling", "scrawl"].contains(w[0]) else { return nil }
        w.removeFirst()
        if w.isEmpty { return continuous ? .autoScroll(.down) : .scroll(.down, 1) }
        guard let direction = Direction(rawValue: w.removeFirst()) else { return nil }
        if continuous { return w.isEmpty ? .autoScroll(direction) : nil }
        switch w.joined(separator: " ") {
        case "": return .scroll(direction, 1)
        case "a little", "little", "a bit", "a little bit", "slightly": return .scroll(direction, 0.35)
        case "a lot", "lot", "more", "fast": return .scroll(direction, 2.5)
        case "continuously", "slowly": return .autoScroll(direction)
        default: break
        }
        if let n = takeCount(&w), w.isEmpty { return .scroll(direction, Double(min(max(n, 1), 20))) }
        if let n = number(w) { return .scroll(direction, Double(min(max(n, 1), 20))) }
        return nil
    }

    private static func parseClick(_ input: [String]) -> Command? {
        var w = input
        var kind = ClickKind.left
        if w.count > 1, ["click", "clique", "tap"].contains(w[1]) {
            switch w[0] {
            case "double": kind = .double
            case "right", "write": kind = .right
            case "left": kind = .left
            default: return nil
            }
            w.removeFirst()
        }
        guard ["click", "clique", "tap"].contains(w[0]) else { return nil }
        w.removeFirst()
        if let first = w.first, first == "on" { w.removeFirst() }
        if w.isEmpty || w == ["here"] || w == ["it"] { return .click(kind) }
        if w.count > 1, w[0] == "number" { w.removeFirst() }
        if let n = number(w, loose: true) { return .clickNumber(n, kind) }
        if w.count > 1, w[0] == "the" { w.removeFirst() }
        if w.count > 1, let last = w.last, ["button", "link", "icon"].contains(last) { w.removeLast() }
        return .clickName(w.joined(separator: " "), kind)
    }

    private static func parseMove(_ input: [String]) -> Command? {
        var w = input
        if w.count > 1, w[0] == "move", ["mouse", "cursor", "pointer"].contains(w[1]) {
            w.removeFirst(2)
        } else if w[0] == "mouse" || w[0] == "move" {
            w.removeFirst()
        } else { return nil }
        guard let first = w.first, let direction = Direction(rawValue: first) else { return nil }
        w.removeFirst()
        if w.last == "pixels" { w.removeLast() }
        if w.isEmpty { return .moveMouse(direction, 100) }
        if w == ["a", "little"] || w == ["a", "bit"] { return .moveMouse(direction, 25) }
        if w == ["a", "lot"] { return .moveMouse(direction, 400) }
        guard let n = number(w) else { return nil }
        return .moveMouse(direction, n)
    }

    private static let modifierWords: [String: Modifiers] = [
        "command": .command, "cmd": .command, "shift": .shift, "option": .option, "alt": .option,
        "control": .control, "ctrl": .control]
    private static let keyWords: [String: String] = [
        "enter": "return", "return": "return", "escape": "escape", "esc": "escape", "tab": "tab",
        "space": "space", "spacebar": "space", "space bar": "space", "delete": "delete", "backspace": "delete",
        "forward delete": "forwarddelete", "up": "up", "down": "down", "left": "left", "right": "right",
        "up arrow": "up", "down arrow": "down", "left arrow": "left", "right arrow": "right",
        "home": "home", "end": "end", "page up": "pageup", "page down": "pagedown",
        "comma": ",", "period": ".", "dot": ".", "slash": "/", "minus": "-", "plus": "=", "equals": "="]

    private static func parsePress(_ input: [String]) -> Command? {
        var w = input
        guard w.count > 1, ["press", "hit"].contains(w[0]) else { return nil }
        w.removeFirst()
        let count = min(max(takeCount(&w) ?? 1, 1), 50)
        var mods: Modifiers = []
        w = w.flatMap { $0.split(separator: "+").map(String.init) }
        while let first = w.first, let mod = modifierWords[first] { mods.insert(mod); w.removeFirst() }
        if w.last == "key" { w.removeLast() }
        let name = w.joined(separator: " ")
        if let key = keyWords[name] { return .key(KeyCombo(key: key, mods: mods), count) }
        if name.count == 1, KeyCodes.code(for: name) != nil { return .key(KeyCombo(key: name, mods: mods), count) }
        if let n = number(w), n < 10 { return .key(KeyCombo(key: String(n), mods: mods), count) }
        if name.hasPrefix("f"), KeyCodes.code(for: name) != nil { return .key(KeyCombo(key: name, mods: mods), count) }
        return nil
    }

    private static let sites: [String: String] = [
        "gmail": "mail.google.com", "google drive": "drive.google.com", "google docs": "docs.google.com",
        "google calendar": "calendar.google.com", "google maps": "maps.google.com", "chatgpt": "chatgpt.com",
        "claude": "claude.ai", "wikipedia": "wikipedia.org", "whatsapp web": "web.whatsapp.com"]

    private static func parseOpen(_ w: [String]) -> Command? {
        guard w.count > 1 else { return nil }
        if w[0] == "search" || w[0] == "google" {
            let rest = w[0] == "search" && w[1] == "for" ? w.dropFirst(2) : w.dropFirst()
            return rest.isEmpty ? nil : .webSearch(rest.joined(separator: " "))
        }
        if w.count > 2, w[0] == "go", w[1] == "to" {
            let name = w.dropFirst(2).joined(separator: " ")
            if case .website(let address)? = site(Array(w.dropFirst(2)), force: true) { return .goTo(name, address: address) }
            return .goTo(name, address: nil)
        }
        if ["open", "launch", "start"].contains(w[0]) {
            var rest = Array(w.dropFirst())
            if rest.count > 1, ["the"].contains(rest[0]) { rest.removeFirst() }
            if rest.count > 1, ["app", "application"].contains(rest[rest.count - 1]) { rest.removeLast() }
            // "open github.com" is a site, "open notes" an app.
            return site(rest, force: false) ?? .openApp(rest.joined(separator: " "))
        }
        if w.count > 2, w[0] == "switch", w[1] == "to" { return .openApp(w.dropFirst(2).joined(separator: " ")) }
        return nil
    }

    private static func site(_ words: [String], force: Bool) -> Command? {
        let spoken = words.joined(separator: " ")
        if force, let known = sites[spoken] { return .website(known) }
        let host = spoken.replacingOccurrences(of: " dot ", with: ".").replacingOccurrences(of: " slash ", with: "/")
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-/_")
        let packed = host.contains(".") ? host.replacingOccurrences(of: " ", with: "") : host
        if packed.rangeOfCharacter(from: allowed.inverted) == nil {
            if packed.contains("."), !packed.hasPrefix("."), !packed.hasSuffix(".") { return .website(packed) }
            if force { return .website(packed + ".com") }
        }
        return force ? .webSearch(spoken) : nil
    }
}

// MARK: - Matching spoken names to things on screen

enum NameMatcher {
    static func squash(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    /// Index of the best match for a spoken name, or nil if nothing is close enough.
    static func best(_ spoken: String, in names: [String]) -> Int? {
        let query = squash(spoken)
        guard !query.isEmpty else { return nil }
        var bestIndex: Int?, bestScore = 0
        for (i, name) in names.enumerated() {
            let candidate = squash(name)
            guard !candidate.isEmpty else { continue }
            var score = 0
            if candidate == query { score = 1000 }
            else if query.count >= 2, candidate.hasPrefix(query) { score = 700 - min(candidate.count - query.count, 200) }
            else if query.count >= 3, wordsContain(name, spoken) { score = 450 - min(candidate.count - query.count, 200) }
            else if query.count >= 5, abs(candidate.count - query.count) <= 2,
                    distance(query, candidate) <= max(1, query.count / 5) { score = 200 }
            if score > bestScore { bestScore = score; bestIndex = i }
        }
        return bestIndex
    }

    private static func words(_ s: String) -> [String] {
        s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    private static func wordsContain(_ name: String, _ spoken: String) -> Bool {
        let haystack = words(name), needle = words(spoken)
        guard !needle.isEmpty, needle.count <= haystack.count else { return false }
        for start in 0...(haystack.count - needle.count) where Array(haystack[start..<(start + needle.count)]) == needle { return true }
        return false
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in 1...a.count {
            var previous = row[0]
            row[0] = i
            for j in 1...b.count {
                let old = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
                previous = old
            }
        }
        return row[b.count]
    }
}

// MARK: - Mac virtual key codes (US layout)

enum KeyCodes {
    private static let table: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25,
        "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "return": 36,
        "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47,
        "tab": 48, "space": 49, "`": 50, "delete": 51, "escape": 53, "home": 115, "pageup": 116,
        "forwarddelete": 117, "end": 119, "pagedown": 121, "left": 123, "right": 124, "down": 125, "up": 126,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101,
        "f10": 109, "f11": 103, "f12": 111]
    static func code(for key: String) -> UInt16? { table[key] }
}
