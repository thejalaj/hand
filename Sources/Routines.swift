import Foundation

/// A phrase the user wrote, and what it does.
struct Routine: Codable, Equatable {
    var id: String
    var phrase: String
    var steps: [RoutineStep]
}

/// One line in a routine. Unticked steps are kept but skipped.
struct RoutineStep: Codable, Equatable {
    enum Action: String, Codable { case openApp, quitApp, keepApp, website, quitOthers, closeTabs, mute, lock, micOff }
    var action: Action
    /// Bundle identifier for apps, full address for websites, otherwise empty.
    var value = ""
    var name = ""
    var enabled = true

    var id: String { action.rawValue + ":" + value }

    var label: String {
        switch action {
        case .openApp, .website: return "Open \(name)"
        case .quitApp: return "Quit \(name)"
        case .keepApp: return "Never quit \(name)"
        case .quitOthers: return "Quit all other apps"
        case .closeTabs: return "Close all browser tabs"
        case .mute: return "Mute sound"
        case .lock: return "Lock the screen"
        case .micOff: return "Turn Hand's microphone off"
        }
    }

    /// Turns what someone types ("gmail.com", "https://x.y/board") into a website step, or nil if it is not one.
    static func website(_ typed: String) -> RoutineStep? {
        var address = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty, address.rangeOfCharacter(from: .whitespaces) == nil else { return nil }
        if !address.contains("://") { address = "https://" + address }
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
        let short = address.components(separatedBy: "://").last ?? host
        return RoutineStep(action: .website, value: address, name: short.hasSuffix("/") ? String(short.dropLast()) : short)
    }
}

/// Which apps a routine closes. "Never quit" always wins, and so do apps the routine itself opens.
enum QuitPlan {
    static let untouchable: Set<String> = ["com.apple.finder", "local.hand.voicecontrol"]

    /// Apps marked "never quit". Their browser tabs are left alone too.
    static func kept(_ steps: [RoutineStep]) -> Set<String> {
        Set(steps.filter { $0.enabled && $0.action == .keepApp }.map(\.value))
    }

    static func appsToQuit(_ steps: [RoutineStep], running: [String]) -> [String] {
        let active = steps.filter(\.enabled)
        func apps(_ action: RoutineStep.Action) -> Set<String> { Set(active.filter { $0.action == action }.map(\.value)) }
        let named = apps(.quitApp)
        let keep = kept(steps).union(untouchable)
        let opened = apps(.openApp)
        let everything = active.contains { $0.action == .quitOthers }
        return running.filter { id in
            if keep.contains(id) { return false }
            return named.contains(id) || (everything && !opened.contains(id))
        }
    }
}

final class RoutineStore {
    /// Called after every change, so the new phrases take effect at once.
    var onChange: () -> Void = {}
    private let settings: UserDefaults
    init(settings: UserDefaults = .standard) { self.settings = settings }

    /// Nothing runs until it is ticked, so the suggestions start unticked.
    private static let suggestions = [
        Routine(id: "start", phrase: "Start my day", steps: [
            RoutineStep(action: .openApp, value: "com.tinyspeck.slackmacgap", name: "Slack", enabled: false),
            RoutineStep(action: .website, value: "https://mail.google.com", name: "Gmail", enabled: false),
            RoutineStep(action: .website, value: "https://calendar.google.com", name: "Google Calendar", enabled: false)]),
        Routine(id: "close", phrase: "Close my day", steps: [
            RoutineStep(action: .quitOthers, enabled: false), RoutineStep(action: .mute, enabled: false),
            RoutineStep(action: .lock, enabled: false)]),
        Routine(id: "everything", phrase: "Close everything", steps: [
            RoutineStep(action: .closeTabs, enabled: false), RoutineStep(action: .quitOthers, enabled: false)])]

    var all: [Routine] {
        if let data = settings.data(forKey: "routines"), let saved = try? JSONDecoder().decode([Routine].self, from: data) { return saved }
        // Keep the steps from the first version, which had only two fixed routines.
        return RoutineStore.suggestions.map { routine in
            var routine = routine
            if let data = settings.data(forKey: "routine." + routine.id),
               let steps = try? JSONDecoder().decode([RoutineStep].self, from: data) { routine.steps = steps }
            return routine
        }
    }

    private func save(_ routines: [Routine]) {
        guard let data = try? JSONEncoder().encode(routines) else { return }
        settings.set(data, forKey: "routines")
        onChange()
    }

    func routine(_ id: String) -> Routine? { all.first { $0.id == id } }
    func steps(_ id: String) -> [RoutineStep] { routine(id)?.steps ?? [] }

    /// What the parser listens for: spoken form to routine.
    var phrases: [String: String] {
        Dictionary(all.map { (CommandParser.spokenForm($0.phrase), $0.id) }, uniquingKeysWith: { first, _ in first })
    }

    func save(_ steps: [RoutineStep], for id: String) {
        var routines = all
        guard let i = routines.firstIndex(where: { $0.id == id }) else { return }
        routines[i].steps = steps
        save(routines)
    }

    /// Adds a step, or ticks it if it is already there.
    func add(_ step: RoutineStep, to id: String) {
        var list = steps(id)
        if let i = list.firstIndex(where: { $0.id == step.id }) { list[i].enabled = true } else { list.append(step) }
        save(list, for: id)
    }

    /// Creates an empty routine with a placeholder phrase and returns it.
    func create() -> Routine {
        var phrase = "My new phrase", n = 2
        while problem(with: phrase, for: "") != nil { phrase = "My new phrase \(n)"; n += 1 }
        let routine = Routine(id: UUID().uuidString, phrase: phrase, steps: [])
        save(all + [routine])
        return routine
    }

    func delete(_ id: String) { save(all.filter { $0.id != id }) }

    /// Changes the phrase, or returns why it cannot be used.
    func rename(_ id: String, to phrase: String) -> String? {
        let phrase = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        if let problem = problem(with: phrase, for: id) { return problem }
        var routines = all
        guard let i = routines.firstIndex(where: { $0.id == id }) else { return nil }
        routines[i].phrase = phrase
        save(routines)
        return nil
    }

    private func problem(with phrase: String, for id: String) -> String? {
        let spoken = CommandParser.spokenForm(phrase)
        let words = spoken.split(separator: " ").map(String.init)
        // One word would be set off by ordinary talk.
        if words.count < 2 { return "Use at least two words" }
        if words.contains("then") { return "Leave out the word “then”" }
        if all.contains(where: { $0.id != id && CommandParser.spokenForm($0.phrase) == spoken }) { return "You already use that phrase" }
        if CommandParser.isBuiltIn(phrase) || PermissionAnswer.parse(phrase) != nil { return "Hand already uses that phrase" }
        return nil
    }

    /// Permission belongs to these exact steps: change them and Hand asks again.
    func target(_ id: String) -> AccessTarget {
        let ids = steps(id).filter(\.enabled).map(\.id).joined(separator: "\n")
        return AccessTarget(key: "routine|" + id + "|" + ids, title: "“\(routine(id)?.phrase ?? "")”")
    }
}
