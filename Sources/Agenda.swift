import Foundation

/// A reminder or a meeting, as shown in the drop-down.
struct AgendaItem: Equatable {
    var id: String
    var title: String
    var date: Date?
    /// False for "sometime that day".
    var hasTime = true
    var isMeeting = false
    var isDone = false

    /// "Book flight @ 6 PM". Late items also need their day.
    func line(isLate: Bool = false, calendar: Calendar = .current) -> String {
        var text = (isMeeting ? "📅 " : "") + title
        guard let date else { return text }
        if isLate { text += ", " + Agenda.day(date, calendar) }
        if hasTime { text += " @ " + Agenda.time(date, calendar) }
        return text
    }
}

/// One line that opens and closes.
struct AgendaSection: Equatable {
    enum Kind: Hashable { case today, late, day(Date), undated }
    var kind: Kind
    var name: String
    var items: [AgendaItem]

    /// "28 Dec (3)" when closed. Finished items are not counted.
    func title(isOpen: Bool) -> String {
        let left = items.filter { !$0.isDone }.count
        return isOpen || left == 0 ? name : "\(name) (\(left))"
    }
}

enum Agenda {
    /// Today first and always there, then what is late, then the coming days that have something.
    static func sections(_ items: [AgendaItem], now: Date = Date(), calendar: Calendar = .current) -> [AgendaSection] {
        let today = calendar.startOfDay(for: now)
        var groups: [AgendaSection.Kind: [AgendaItem]] = [:]
        for item in items {
            let start = item.date.map { calendar.startOfDay(for: $0) }
            let kind: AgendaSection.Kind
            if let start { kind = start == today ? .today : start < today ? .late : .day(start) } else { kind = .undated }
            groups[kind, default: []].append(item)
        }
        let days = Set(items.compactMap { $0.date.map { calendar.startOfDay(for: $0) } }).filter { $0 > today }.sorted()
        var result = [AgendaSection(kind: .today, name: "Today, " + day(today, calendar), items: sorted(groups[.today]))]
        if let late = groups[.late] { result.append(AgendaSection(kind: .late, name: "Late", items: sorted(late))) }
        let year = calendar.component(.year, from: now)
        for date in days {
            let other = calendar.component(.year, from: date)
            let name = day(date, calendar) + (other == year || date.timeIntervalSince(today) < 180 * 86400 ? "" : " \(other)")
            result.append(AgendaSection(kind: .day(date), name: name, items: sorted(groups[.day(date)])))
        }
        if let undated = groups[.undated] { result.append(AgendaSection(kind: .undated, name: "No date", items: sorted(undated))) }
        return result
    }

    /// By time. Those without one come last within their day.
    private static func sorted(_ items: [AgendaItem]?) -> [AgendaItem] {
        (items ?? []).sorted { a, b in
            if a.hasTime != b.hasTime { return a.hasTime }
            let first = a.date ?? .distantFuture, second = b.date ?? .distantFuture
            return first == second ? a.title < b.title : first < second
        }
    }

    /// "27 Dec"
    static func day(_ date: Date, _ calendar: Calendar) -> String {
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let parts = calendar.dateComponents([.day, .month], from: date)
        return "\(parts.day ?? 1) " + months[((parts.month ?? 1) - 1) % 12]
    }

    /// "6 PM", "6:30 PM"
    static func time(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let h = parts.hour ?? 0, m = parts.minute ?? 0
        let clock = h % 12 == 0 ? "12" : String(h % 12)
        return clock + (m == 0 ? "" : m < 10 ? ":0\(m)" : ":\(m)") + (h < 12 ? " AM" : " PM")
    }
}
