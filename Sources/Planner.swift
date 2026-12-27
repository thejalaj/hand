import AppKit
import EventKit

/// Apple's Reminders and Calendar. Reminders notify on time even when Hand is closed.
@MainActor
final class Planner {
    /// Something changed, here or in another app.
    var onChange: () -> Void = {}

    private let store = EKEventStore()
    private let settings = UserDefaults.standard

    init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange() }
        }
    }

    // MARK: Permission

    enum Access { case notAsked, denied, allowed }

    /// 3 is "authorized", called "full access" since macOS 14.
    func access(_ type: EKEntityType) -> Access {
        switch EKEventStore.authorizationStatus(for: type).rawValue {
        case 0: return .notAsked
        case 3: return .allowed
        default: return .denied
        }
    }

    /// Asks the first time. Later only System Settings can change the answer, so open that.
    func allow(_ type: EKEntityType) {
        guard access(type) == .notAsked else {
            let pane = type == .reminder ? "Privacy_Reminders" : "Privacy_Calendars"
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane) { NSWorkspace.shared.open(url) }
            return
        }
        request(type) { [weak self] _ in
            self?.store.reset() // otherwise it may go on as if not allowed
            self?.onChange()
        }
    }

    private func request(_ type: EKEntityType, _ done: @escaping @MainActor (Bool) -> Void) {
        let answer: @Sendable (Bool, Error?) -> Void = { allowed, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { done(allowed) } }
        }
        if #available(macOS 14.0, *) {
            if type == .reminder { store.requestFullAccessToReminders(completion: answer) } else { store.requestFullAccessToEvents(completion: answer) }
        } else {
            store.requestAccess(to: type, completion: answer)
        }
    }

    // MARK: Reading

    /// Reminders of any day, and meetings of the next two weeks.
    func load(_ done: @escaping @MainActor ([AgendaItem]) -> Void) {
        let meetings = self.meetings()
        guard access(.reminder) == .allowed else { done(meetings); return }
        let open = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        // What was finished today stays in the list, so a wrong tick can be taken back.
        let finished = store.predicateForCompletedReminders(withCompletionDateStarting: Calendar.current.startOfDay(for: Date()), ending: nil, calendars: nil)
        let store = self.store
        Planner.fetch(store, open) { first in
            Planner.fetch(store, finished) { second in
                DispatchQueue.main.async { MainActor.assumeIsolated { done(meetings + first + second) } }
            }
        }
    }

    /// EventKit answers on a background thread, so turn its objects into plain values there.
    nonisolated private static func fetch(_ store: EKEventStore, _ what: NSPredicate, _ done: @escaping @Sendable ([AgendaItem]) -> Void) {
        let answer: @Sendable ([EKReminder]?) -> Void = { found in
            done((found ?? []).map { reminder in
                let due = reminder.dueDateComponents
                return AgendaItem(id: reminder.calendarItemIdentifier, title: reminder.title ?? "Reminder", date: due.flatMap { Calendar.current.date(from: $0) },
                                  hasTime: due?.hour != nil, isDone: reminder.isCompleted)
            })
        }
        _ = store.fetchReminders(matching: what, completion: answer)
    }

    private func meetings() -> [AgendaItem] {
        let today = Calendar.current.startOfDay(for: Date())
        guard access(.event) == .allowed, let end = Calendar.current.date(byAdding: .day, value: 14, to: today) else { return [] }
        let done = doneMeetings
        var result: [AgendaItem] = []
        for event in store.events(matching: store.predicateForEvents(withStart: today, end: end, calendars: nil)) {
            // Birthdays and holidays last all day.
            guard !event.isAllDay, event.status != .canceled, let start = event.startDate, start >= today else { continue }
            if (event.attendees ?? []).contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) { continue }
            // Every meeting of a series has the same identifier.
            let id = "\(event.eventIdentifier ?? event.title ?? "")|\(Int(start.timeIntervalSince1970))"
            result.append(AgendaItem(id: id, title: event.title ?? "Meeting", date: start, isMeeting: true, isDone: done[id] != nil))
        }
        return result
    }

    // MARK: Changing

    /// Calendar has no "done", so Hand remembers that for meetings itself.
    private var doneMeetings: [String: Double] { settings.dictionary(forKey: "doneMeetings") as? [String: Double] ?? [:] }

    /// Returns what went wrong, if anything.
    func setDone(_ item: AgendaItem, _ isDone: Bool) -> String? {
        if item.isMeeting {
            let today = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
            var done = doneMeetings.filter { $0.value >= today }
            done[item.id] = isDone ? item.date?.timeIntervalSince1970 : nil
            settings.set(done, forKey: "doneMeetings")
            return nil
        }
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return "That reminder is gone" }
        reminder.isCompleted = isDone
        do { try store.save(reminder, commit: true) } catch { return "Couldn't change it: \(error.localizedDescription)" }
        return nil
    }

    /// Calls back with nil, or with what went wrong. Without a time, the reminder is for that day and does not notify.
    func add(_ text: String, at date: Date, hasTime: Bool = true, _ done: @escaping @MainActor (String?) -> Void) {
        request(.reminder) { [weak self] allowed in
            guard let self else { return }
            done(allowed ? self.save(text, date, hasTime) : "Allow Hand in Privacy & Security > Reminders")
        }
    }

    private func save(_ text: String, _ date: Date, _ hasTime: Bool) -> String? {
        guard let list = store.defaultCalendarForNewReminders() else { return "Open the Reminders app once, then try again" }
        let reminder = EKReminder(eventStore: store)
        let title = CopiedItem(text: text).title
        reminder.title = title
        if title != text { reminder.notes = text }
        if let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), ["http", "https"].contains(url.scheme ?? "") { reminder.url = url }
        reminder.calendar = list
        let parts: Set<Calendar.Component> = hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
        reminder.dueDateComponents = Calendar.current.dateComponents(parts, from: date)
        if hasTime { reminder.addAlarm(EKAlarm(absoluteDate: date)) }
        do { try store.save(reminder, commit: true) } catch { return "Couldn't save the reminder: \(error.localizedDescription)" }
        return nil
    }

    /// "today at 5:30 PM"
    static func say(_ date: Date, hasTime: Bool = true) -> String {
        let format = DateFormatter()
        format.dateStyle = .medium
        format.timeStyle = hasTime ? .short : .none
        format.doesRelativeDateFormatting = true
        return format.string(from: date)
    }
}
