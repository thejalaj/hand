import Foundation

/// A moment as people say it: "in 20 minutes", "at 5", "tomorrow morning", "Monday at 9:30".
struct When: Equatable {
    enum Day: Equatable { case soonest, today, tomorrow, weekday(Int) } // 1 is Sunday, as in Calendar
    enum Part: Equatable { case morning, afternoon, evening, night }

    /// From now, if it was said that way.
    var minutes: Int?
    var day = Day.soonest
    var part: Part?
    var hour: Int?
    var minute = 0
    /// Nil when neither "am" nor "pm" was said.
    var isAfternoon: Bool?

    /// "Today" and nothing more: for today's list, at no particular time.
    var isAllToday: Bool { day == .today && hour == nil && part == nil && minutes == nil }

    // MARK: Reading

    private static let weekdays = ["sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7]
    private static let units = ["minute": 1, "minutes": 1, "min": 1, "mins": 1, "hour": 60, "hours": 60, "hr": 60, "hrs": 60,
                                "day": 1440, "days": 1440, "week": 10080, "weeks": 10080]

    /// Reads a time from the start of the words. Returns it with the number of words used.
    static func parse(_ words: [String]) -> (when: When, used: Int)? {
        guard let first = words.first else { return nil }
        if first == "in" || first == "after", let span = duration(Array(words.dropFirst())) {
            return (When(minutes: span.minutes), span.used + 1)
        }
        var when = When(), i = 0, found = false
        while i < words.count {
            var j = i, hasAt = false
            while j < words.count, ["on", "at", "by", "around", "this", "next", "the", "in"].contains(words[j]) {
                if ["at", "by", "around"].contains(words[j]) { hasAt = true }
                j += 1
            }
            guard j < words.count else { break }
            let word = words[j]
            if word == "today" { when.day = .today }
            else if word == "tomorrow" { when.day = .tomorrow }
            else if word == "tonight" { when.day = .today; when.part = .night }
            else if let n = weekdays[word] { when.day = .weekday(n) }
            else if word == "morning" { when.part = .morning }
            else if word == "afternoon" { when.part = .afternoon }
            else if word == "evening" { when.part = .evening }
            else if word == "night" { when.part = .night }
            else if word == "noon" { when.hour = 12; when.isAfternoon = true }
            else if when.hour == nil, let used = when.readClock(Array(words[j...]), isSure: hasAt || found) { i = j + used; found = true; continue }
            else { break }
            i = j + 1
            found = true
        }
        return found ? (when, i) : nil
    }

    private static func duration(_ words: [String]) -> (minutes: Int, used: Int)? {
        if words.starts(with: ["half", "an", "hour"]) { return (30, 3) }
        if words.count > 1, words[0] == "a" || words[0] == "an", let unit = units[words[1]] { return (unit, 2) }
        for length in stride(from: min(3, words.count - 1), through: 1, by: -1) {
            guard let n = CommandParser.number(Array(words[..<length]), loose: true), n > 0, let unit = units[words[length]] else { continue }
            var total = n * unit, used = length + 1
            // "one hour and 30 minutes"
            var rest = Array(words[used...]), extra = 0
            if rest.first == "and" { rest.removeFirst(); extra = 1 }
            if unit == 60, rest.count > 1, let more = CommandParser.number([rest[0]]), units[rest[1]] == 1 { total += more; used += extra + 2 }
            return (total, used)
        }
        return nil
    }

    /// "5", "5:30", "5 30 pm", "5pm", "five". A bare number counts only when `isSure`.
    private mutating func readClock(_ words: [String], isSure: Bool) -> Int? {
        var text = words[0].replacingOccurrences(of: ".", with: ":"), used = 1, ending: Bool?
        for (suffix, value) in [("p:m", true), ("a:m", false), ("pm", true), ("am", false)] where text.hasSuffix(suffix) && text.count > suffix.count {
            text.removeLast(suffix.count)
            ending = value
            break
        }
        let parts = text.split(separator: ":").map(String.init)
        guard let head = parts.first, parts.count <= 2, let h = Int(head) ?? CommandParser.number([head]), (0...23).contains(h) else { return nil }
        var m = 0, hasMinutes = false
        if parts.count == 2 {
            guard parts[1].count == 2, let value = Int(parts[1]), value < 60 else { return nil }
            m = value
            hasMinutes = true
        } else if ending == nil, words.count > used, let value = Int(words[used]) ?? CommandParser.number([words[used]]), (10...59).contains(value) {
            m = value
            hasMinutes = true
            used += 1
        }
        if ending == nil, words.count > used {
            if ["pm", "p.m"].contains(words[used]) { ending = true; used += 1 }
            else if ["am", "a.m"].contains(words[used]) { ending = false; used += 1 }
            else if ["o'clock", "oclock", "baje"].contains(words[used]) { used += 1; hasMinutes = true }
        }
        guard isSure || hasMinutes || ending != nil else { return nil }
        hour = h
        minute = m
        isAfternoon = ending
        return used
    }

    // MARK: Working it out

    /// The moment meant, or nil if it has passed.
    func date(from now: Date, calendar: Calendar = .current) -> Date? {
        if let minutes { return now.addingTimeInterval(Double(minutes) * 60) }
        let today = calendar.startOfDay(for: now)
        func moment(_ days: Int, _ h: Int) -> Date? {
            calendar.date(byAdding: .day, value: days, to: today).flatMap { calendar.date(bySettingHour: h, minute: minute, second: 0, of: $0) }
        }
        var h = hour ?? (part == .afternoon ? 14 : part == .evening ? 18 : part == .night ? 21 : 9)
        var isCertain = hour == nil || h > 12 || h == 0
        if hour != nil, h <= 12 {
            if let isAfternoon {
                h = h % 12 + (isAfternoon ? 12 : 0)
                isCertain = true
            } else if let part {
                h = part == .morning ? h % 12 : h % 12 + 12
                isCertain = true
            }
        }
        switch day {
        case .tomorrow, .weekday:
            // "Tomorrow at 5" is the afternoon, "tomorrow at 9" the morning.
            if !isCertain, h < 7 { h += 12 }
            var days = 1
            if case .weekday(let n) = day { days = (n - calendar.component(.weekday, from: now) + 7) % 7; if days == 0 { days = 7 } }
            return moment(days, h)
        case .today, .soonest:
            var choices: [Date?] = isCertain ? [moment(0, h)] : [moment(0, h % 12), moment(0, h % 12 + 12)]
            if day == .soonest { choices += isCertain ? [moment(1, h)] : [moment(1, h % 12), moment(1, h % 12 + 12)] }
            let later = choices.compactMap { $0 }.filter { $0 > now }
            // "At 5", said late at night, does not mean 5 in the morning.
            return later.first { isCertain || (7...22).contains(calendar.component(.hour, from: $0)) } ?? later.first
        }
    }
}
