import Foundation

/// A question for an AI chat, usually with a picture of the screen.
struct Ask: Equatable {
    enum Assistant: String, CaseIterable {
        case claude, chatgpt, gemini

        var name: String { self == .claude ? "Claude" : self == .chatgpt ? "ChatGPT" : "Gemini" }
        var host: String { self == .claude ? "claude.ai" : self == .chatgpt ? "chatgpt.com" : "gemini.google.com" }
        var newChat: String { self == .claude ? "https://claude.ai/new" : self == .chatgpt ? "https://chatgpt.com/" : "https://gemini.google.com/app" }

        /// True for the address of one conversation, not the start page.
        func isChat(_ url: URL) -> Bool {
            guard owns(url) else { return false }
            let parts = url.path.split(separator: "/")
            switch self {
            case .claude: return parts.count >= 2 && parts[0] == "chat"
            case .chatgpt: return parts.count >= 2 && parts.contains("c")
            case .gemini: return parts.count >= 2 && parts.contains("app") && parts.last != "app"
            }
        }

        func owns(_ url: URL) -> Bool { url.scheme == "https" && url.host?.lowercased() == host }
    }

    enum Picture: Equatable { case screen, window, selection, none }

    var assistant: Assistant
    /// False continues the last chat.
    var isNew = true
    var picture = Picture.screen
    /// Empty when only the assistant was named; Hand then asks for the question.
    var question = ""

    // MARK: Understanding the sentence

    private static let names: [([String], Assistant)] = [
        (["chat", "gpt"], .chatgpt), (["chat", "g", "p", "t"], .chatgpt), (["g", "p", "t"], .chatgpt), (["chatgpt"], .chatgpt), (["gpt"], .chatgpt),
        (["gbt"], .chatgpt), (["chat", "gbt"], .chatgpt), (["claude"], .claude), (["claud"], .claude), (["cloud"], .claude), (["clod"], .claude),
        (["gemini"], .gemini), (["jemini"], .gemini), (["gemeni"], .gemini)]
    private static let openers: Set<String> = ["please", "okay", "ok", "and", "then", "now", "can", "you", "a", "an", "the", "my", "in", "on", "with", "to"]
    private static let newWords: Set<String> = ["new", "fresh"]
    private static let oldWords: Set<String> = ["old", "same", "previous", "last", "existing", "current", "earlier"]
    private static let chatWords: Set<String> = ["chat", "session", "conversation", "thread"]

    /// "ask Claude what this means", "take a screenshot and ask GPT in the old chat to explain it",
    /// "in a new session ask Gemini...", "ask Claude without a screenshot...".
    static func parse(_ words: [String]) -> Ask? {
        let clean = words.map(CommandParser.clean)
        guard let spot = clean.firstIndex(of: "ask"), spot < clean.count - 1 else { return nil }
        guard let match = names.first(where: { Array(clean[(spot + 1)...].prefix($0.0.count)) == $0.0 }) else { return nil }
        var ask = Ask(assistant: match.1)

        // Everything before "ask" must be about how to ask, or this is ordinary talk.
        var before = Array(clean[..<spot])
        while !before.isEmpty {
            if let used = ask.takeOption(before) { before.removeFirst(used) }
            else if openers.contains(before[0]) { before.removeFirst() }
            else { return nil }
        }
        var rest = Array(words[(spot + 1 + match.0.count)...])
        while let used = ask.takeOption(rest.map(CommandParser.clean)) { rest.removeFirst(used) }
        // The same choices may come at the end: "... in the old chat".
        for length in stride(from: min(6, rest.count), through: 2, by: -1) {
            let tail = rest.suffix(length).map(CommandParser.clean)
            if ["in", "on", "with", "without", "using"].contains(tail[0]), ask.takeOption(tail) == length { rest.removeLast(length); break }
        }
        let start = rest.map(CommandParser.clean)
        if let first = start.first, first == "that" || first == "to", start.count > 1 { rest.removeFirst() }
        ask.question = rest.joined(separator: " ")
        // "What's in this window" should show only that window.
        let text = " " + rest.map(CommandParser.clean).joined(separator: " ") + " "
        if ask.picture == .screen, text.contains(" this window ") { ask.picture = .window }
        return ask
    }

    /// Reads one choice from the start of the words and returns how many it used.
    private mutating func takeOption(_ words: [String]) -> Int? {
        var i = 0
        func skip(_ allowed: Set<String>) { while i < words.count, allowed.contains(words[i]) { i += 1 } }

        if words.first == "without" {
            i = 1
            skip(["a", "any", "the"])
            guard i < words.count, ["screenshot", "picture", "image"].contains(words[i]) else { return nil }
            picture = .none
            return i + 1
        }
        if ["select", "choose", "crop"].contains(words.first ?? "") {
            i = 1
            skip(["a", "an", "the", "part", "of", "some"])
            guard i < words.count, ["area", "region", "part", "screen"].contains(words[i]) else { return nil }
            picture = .selection
            return i + 1
        }
        skip(["take", "with", "a", "the", "this", "using"])
        if i < words.count, ["screenshot", "screen"].contains(words[i]) {
            // "with this screen..." is part of a question; "screenshot" is not.
            guard words[i] == "screenshot" || words.first == "take" else { return nil }
            i += 1
            if i + 2 < words.count, words[i] == "of", words[i + 1] == "this" || words[i + 1] == "the", words[i + 2] == "window" { picture = .window; i += 3 }
            return i
        }
        i = 0
        skip(["in", "on", "using", "with", "a", "the", "my", "our"])
        guard i + 1 < words.count else { return nil }
        let isNewWord = Ask.newWords.contains(words[i])
        guard isNewWord || Ask.oldWords.contains(words[i]), Ask.chatWords.contains(words[i + 1]) else { return nil }
        isNew = isNewWord
        return i + 2
    }

    // MARK: Words for people

    var summary: String {
        let shown = question.isEmpty ? "a question" : "“\(question)”"
        let extra: String
        switch picture {
        case .screen: extra = " with a picture of your screen"
        case .window: extra = " with a picture of this window"
        case .selection: extra = " with the area you select"
        case .none: extra = ""
        }
        return "ask \(assistant.name) \(shown)\(extra), in \(isNew ? "a new" : "the last") chat"
    }

    /// Allowed separately for each assistant, and separately for pictures.
    var target: AccessTarget {
        picture == .none
            ? AccessTarget(key: "ask|\(assistant.rawValue)", title: "questions to \(assistant.name)")
            : AccessTarget(key: "ask|\(assistant.rawValue)|picture", title: "pictures of your screen to \(assistant.name)")
    }
}

// MARK: - Answers

extension Ask {
    /// Finds the answer in everything written on a chat page: what follows the last time the question appears.
    static func answer(in page: String, to question: String) -> String? {
        func plain(_ s: String) -> String { s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
        let lines = page.components(separatedBy: "\n").map(plain)
        let wanted = NameMatcher.squash(question)
        guard !wanted.isEmpty else { return nil }
        // The question may be spread over several lines, so match on letters only.
        var text = "", ends: [Int] = []
        for line in lines { text += NameMatcher.squash(line); ends.append(text.count) }
        guard let found = text.range(of: wanted, options: .backwards) else { return nil }
        let end = text.distance(from: text.startIndex, to: found.upperBound)
        guard let last = ends.firstIndex(where: { $0 >= end }) else { return nil }

        let furniture: Set<String> = ["retry", "copy", "share", "edit", "show more", "show less", "good response", "bad response", "read aloud", "sources",
                                      "chatgpt said:", "chatgpt said", "gemini said", "gemini said:", "claude responded:", "claude said:", "you said:", "you said",
                                      "thinking", "thinking...", "thinking…", "show thinking", "just a sec...", "analyzing image", "looking at the image"]
        let kept = lines[(last + 1)...].filter { line in
            let low = line.lowercased()
            if low.isEmpty || furniture.contains(low) { return false }
            if low.contains("can make mistakes") || low.contains("double-check") || low.hasPrefix("thought for ") { return false }
            // The time under a message
            return low.range(of: #"^\d{1,2}:\d{2}( ?[ap]m)?$"#, options: .regularExpression) == nil
        }
        return kept.isEmpty ? nil : kept.joined(separator: "\n")
    }

    /// Without the signs that sound odd when read aloud.
    static func spoken(_ text: String) -> String {
        var s = text.replacingOccurrences(of: "```[\\s\\S]*?```", with: " There is some code here, shown in the window. ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?m)^\s*(#{1,6}|[-*•]|>)\s+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\*\*|__|`"#, with: "", options: .regularExpression)
        // A line end is a pause.
        return s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .map { ".!?:;,।".contains($0.last ?? ".") ? $0 : $0 + "." }.joined(separator: " ")
    }
}
