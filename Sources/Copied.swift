import Foundation

/// Which copied item someone means.
enum CopiedPick: Equatable {
    /// 1 is the newest.
    case recent(Int)
    case important(Int)
    case named(String)

    /// Reads "the last item", "second last copied", "number 3", "important 2" or words from the item.
    static func parse(_ words: [String]) -> CopiedPick {
        var rest = words, isImportant = false, number: Int?
        if let i = rest.firstIndex(of: "important") { rest.remove(at: i); isImportant = true }
        // "one" is a number only in "number one" and "item one".
        for i in rest.indices.dropFirst() where ["number", "item"].contains(rest[i - 1]) {
            if let n = CommandParser.number([rest[i]], loose: true) { number = n; rest.removeSubrange((i - 1)...i); break }
        }
        let filler: Set<String> = ["the", "a", "my", "this", "that", "it", "copied", "copy", "copies", "item", "items", "clipboard", "text", "thing", "one",
                                   "entry", "number", "from", "of", "to", "i", "same", "was", "just", "about", "here", "history"]
        rest.removeAll { filler.contains($0) }
        if number == nil, let i = rest.firstIndex(where: { TabPick.ordinal($0) != nil || Int($0) != nil }) {
            number = TabPick.ordinal(rest[i]) ?? Int(rest[i])
            rest.remove(at: i)
        }
        if rest == ["previous"] || rest == ["before"] || rest == ["before", "last"] { number = 2; rest = [] }
        if rest.allSatisfy({ ["last", "latest", "recent", "newest", "recently", "most"].contains($0) }) { rest = [] }
        guard rest.isEmpty else { return .named(rest.joined(separator: " ")) }
        let n = max(number ?? 1, 1)
        return isImportant ? .important(n) : .recent(n)
    }
}

struct CopiedItem: Codable, Equatable {
    var text: String
    var isImportant = false
    var date = Date()

    /// One line, for lists.
    var title: String {
        let line = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        return line.count > 80 ? String(line.prefix(79)) + "…" : line
    }
}

/// Recently copied text. Only items marked important are written to disk; the rest is forgotten when Hand quits.
final class CopiedStore {
    static let limit = 30
    static let longest = 50_000
    private(set) var items: [CopiedItem] = []
    private let settings: UserDefaults

    init(settings: UserDefaults = .standard) {
        self.settings = settings
        if let data = settings.data(forKey: "importantCopies"), let saved = try? JSONDecoder().decode([CopiedItem].self, from: data) { items = saved }
    }

    var important: [CopiedItem] { items.filter(\.isImportant) }

    /// Puts text on top. Copying the same thing again moves it up and keeps its mark.
    func add(_ text: String, now: Date = Date()) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= CopiedStore.longest else { return }
        var item = CopiedItem(text: text, date: now)
        if let i = items.firstIndex(where: { $0.text == text }) { item.isImportant = items.remove(at: i).isImportant }
        items.insert(item, at: 0)
        // Important items never count towards the limit.
        while items.count - important.count > CopiedStore.limit, let last = items.lastIndex(where: { !$0.isImportant }) { items.remove(at: last) }
        if item.isImportant { save() }
    }

    func find(_ pick: CopiedPick) -> CopiedItem? {
        switch pick {
        case .recent(let n): return items.indices.contains(n - 1) ? items[n - 1] : nil
        case .important(let n): return important.indices.contains(n - 1) ? important[n - 1] : nil
        case .named(let words): return TabPick.closest(words, in: items.map { String($0.text.prefix(2000)) }).map { items[$0.index] }
        }
    }

    func mark(_ item: CopiedItem, important: Bool) {
        guard let i = items.firstIndex(where: { $0.text == item.text }) else { return }
        items[i].isImportant = important
        save()
    }

    func remove(_ item: CopiedItem) {
        items.removeAll { $0.text == item.text }
        save()
    }

    /// Forgets everything not marked important.
    func clear() { items = important }

    private func save() { settings.set(try? JSONEncoder().encode(important), forKey: "importantCopies") }
}

/// Something to be reminded of. `when` is nil if no time was said; Hand then asks.
struct Remind: Equatable {
    enum What: Equatable { case text(String), copied(CopiedPick) }
    var what: What
    var when: When?
}

enum CopiedCommand {
    /// "paste the last copied item", "mark this important", "remind me about this at 5", "remind me to call Rahul in 20 minutes".
    static func parse(_ raw: [String]) -> Command? {
        let words = raw.map(CommandParser.clean).filter { !$0.isEmpty }
        guard let first = words.first else { return nil }
        if first == "paste", words.count > 1 {
            // "Paste it here" is the ordinary paste.
            if words.dropFirst().allSatisfy({ ["it", "this", "that", "here"].contains($0) }) { return .key(KeyCombo(key: "v", mods: .command), 1) }
            return .paste(CopiedPick.parse(Array(words.dropFirst())))
        }
        if ["mark", "star", "unmark", "unstar"].contains(first), words.count > 1 {
            var rest = Array(words.dropFirst())
            let isOn = !first.hasPrefix("un") && !rest.contains("not") && !rest.contains("unimportant")
            if first == "mark" || first == "unmark" {
                guard rest.last == "important" || rest.last == "unimportant" else { return first == "unmark" ? .mark(CopiedPick.parse(rest), false) : nil }
                rest.removeLast()
            }
            rest.removeAll { ["as", "not"].contains($0) }
            // To unmark by number, count among the important ones only if that is what was said.
            return .mark(CopiedPick.parse(rest), isOn)
        }
        return remind(raw, words)
    }

    private static func remind(_ raw: [String], _ words: [String]) -> Command? {
        guard raw.count == words.count else { return nil }
        let openings = [["remind", "me"], ["set", "a", "reminder"], ["set", "reminder"], ["create", "a", "reminder"], ["add", "a", "reminder"], ["add", "reminder"]]
        guard let opening = openings.first(where: { words.starts(with: $0) }) else { return nil }
        var rest = Array(words[opening.count...]), text = Array(raw[opening.count...]), when: When?
        if let found = When.parse(rest) {
            when = found.when
            rest.removeFirst(found.used)
            text.removeFirst(found.used)
        } else {
            // The time must reach the end: "call the 5 star hotel" has none.
            for i in rest.indices {
                if let found = When.parse(Array(rest[i...])), found.used == rest.count - i {
                    when = found.when
                    rest.removeSubrange(i...)
                    text.removeSubrange(i...)
                    break
                }
            }
        }
        while let word = rest.first, ["to", "about", "of", "for", "that"].contains(word), rest.count > 1 || word != "that" {
            rest.removeFirst()
            text.removeFirst()
        }
        let pointing: Set<String> = ["this", "it", "that", "same", "the", "copied", "item", "copy", "last", "recent", "text", "link", "one", "clipboard", "number"]
        if rest.allSatisfy({ pointing.contains($0) || TabPick.ordinal($0) != nil || Int($0) != nil }) {
            return .remind(Remind(what: .copied(CopiedPick.parse(rest.filter { $0 != "link" })), when: when))
        }
        return .remind(Remind(what: .text(text.joined(separator: " ")), when: when))
    }
}
