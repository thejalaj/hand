import Foundation

/// Which tab someone asked for.
enum TabPick: Equatable {
    /// Counted from 1.
    case number(Int)
    /// 1 is the last tab, 2 the one before it.
    case fromEnd(Int)
    case named(String)

    /// Position in a row of tabs, or nil if there is no such tab.
    func index(in titles: [String]) -> Int? {
        switch self {
        case .number(let n): return (1...max(titles.count, 1)).contains(n) && !titles.isEmpty ? n - 1 : nil
        case .fromEnd(let n): return n >= 1 && n <= titles.count ? titles.count - n : nil
        case .named(let name): return TabPick.closest(name, in: titles)?.index
        }
    }

    /// "third", "3rd" or nil.
    static func ordinal(_ word: String) -> Int? {
        let names = ["first": 1, "second": 2, "third": 3, "fourth": 4, "forth": 4, "fifth": 5, "sixth": 6, "seventh": 7,
                     "eighth": 8, "ninth": 9, "tenth": 10, "eleventh": 11, "twelfth": 12]
        if let n = names[word] { return n }
        for ending in ["st", "nd", "rd", "th"] where word.hasSuffix(ending) {
            if let n = Int(word.dropLast(2)), n > 0 { return n }
        }
        return nil
    }

    /// "go to the 3rd tab", "tab 4", "last tab", "last 4th tab", "4th last tab", "switch to gmail tab".
    static func parse(_ words: [String]) -> TabPick? {
        guard let spot = words.firstIndex(where: { $0 == "tab" || $0 == "tabs" }) else { return nil }
        if ["close", "new", "next", "previous", "reopen", "duplicate"].contains(words[0]) { return nil }
        var rest = words
        rest.remove(at: spot)
        var asked = false
        for verb in [["go", "back", "to"], ["go", "to"], ["goto"], ["switch", "to"], ["move", "to"], ["jump", "to"], ["change", "to"],
                     ["take", "me", "to"], ["bring", "up"], ["open"], ["show", "me"], ["show"], ["select"], ["find"], ["search", "for"], ["search"], ["switch"]]
        where Array(rest.prefix(verb.count)) == verb {
            rest.removeFirst(verb.count)
            asked = true
            break
        }
        rest = rest.filter { !["the", "my", "number", "no", "a", "called", "named"].contains($0) }
        guard !rest.isEmpty else { return nil }

        // Counting from the end
        let end: Set<String> = ["last", "end"]
        if rest.contains(where: end.contains) {
            let others = rest.filter { !end.contains($0) && !["from", "to", "of"].contains($0) }
            if others.isEmpty { return .fromEnd(1) }
            if others.count == 1, let n = ordinal(others[0]) { return .fromEnd(n) }
            if let n = CommandParser.number(others), n > 0 { return .fromEnd(n) }
        }
        if rest.count == 1, let n = ordinal(rest[0]) { return .number(n) }
        if let n = CommandParser.number(rest, loose: true), n > 0 { return .number(n) }
        // A name needs a verb, or "I closed that tab" in ordinary talk would count.
        return asked ? .named(rest.joined(separator: " ")) : nil
    }

    // MARK: Closest title

    /// The best title for a spoken name, with how sure it is from 0 to 1.
    static func closest(_ spoken: String, in titles: [String]) -> (index: Int, score: Double)? {
        let filler: Set<String> = ["the", "a", "an", "my", "page", "site", "website", "of", "on", "in", "for", "with"]
        let all = words(spoken)
        let wanted = all.filter { !filler.contains($0) }.isEmpty ? all : all.filter { !filler.contains($0) }
        guard !wanted.isEmpty else { return nil }
        var best: (index: Int, score: Double)?
        for (i, title) in titles.enumerated() {
            let score = similarity(wanted, title)
            if score >= 0.6, score > (best?.score ?? 0) { best = (i, score) }
        }
        return best
    }

    private static func words(_ s: String) -> [String] {
        s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    private static func similarity(_ wanted: [String], _ title: String) -> Double {
        let joined = wanted.joined()
        // "git hub" for GitHub, "you tube" for YouTube
        if joined.count >= 4, NameMatcher.squash(title).contains(joined) { return 1 }
        let have = words(title)
        var total = 0.0
        for word in wanted {
            var best = 0.0
            for candidate in have { best = max(best, alike(word, candidate)) }
            total += best
        }
        return total / Double(wanted.count)
    }

    private static func alike(_ a: String, _ b: String) -> Double {
        if a == b { return 1 }
        let shorter = min(a.count, b.count), longer = max(a.count, b.count)
        if shorter >= 3, a.hasPrefix(b) || b.hasPrefix(a) { return 0.85 }
        guard shorter >= 4 else { return 0 }
        let closeness = 1 - Double(NameMatcher.distance(a, b)) / Double(longer)
        return closeness >= 0.6 ? closeness * 0.9 : 0
    }
}
