import Foundation

/// An app, or one website in one browser, that Hand needs permission for.
struct AccessTarget: Equatable, Sendable {
    let key: String
    let title: String
    /// False when the page could not be identified: permission then covers one command only.
    var canRemember = true

    /// What the user is asked.
    var question: String {
        if key.hasPrefix("routine|") { return "Run \(title)?" }
        if key.hasPrefix("ask|") { return "Send \(title)?" }
        return "Allow Hand to control \(title)?"
    }

    static func app(id: String, name: String) -> AccessTarget {
        AccessTarget(key: "app|" + id, title: name)
    }

    /// Permission is per site, so every page of github.com counts as one.
    static func page(_ url: URL?, browserID: String, browserName: String) -> AccessTarget {
        guard let url else {
            return AccessTarget(key: "unknown|" + browserID, title: "this page in \(browserName)", canRemember: false)
        }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = url.host?.lowercased(), !host.isEmpty else {
            // New tab, settings and other pages that belong to the browser itself.
            return app(id: browserID, name: browserName)
        }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return AccessTarget(key: "site|" + browserID + "|" + host, title: "\(host) in \(browserName)")
    }
}

enum PermissionAnswer: Equatable {
    case allow, always, deny

    /// Only these exact phrases count, so ordinary talk ("yes", "okay") cannot grant anything.
    static func parse(_ text: String) -> PermissionAnswer? {
        let phrase = text.split(whereSeparator: { $0.isWhitespace })
            .map { CommandParser.clean(String($0)) }.filter { !$0.isEmpty }.joined(separator: " ")
        switch phrase {
        case "allow", "allow it", "allow once": return .allow
        case "always allow", "allow always": return .always
        case "don't allow", "do not allow", "dont allow", "deny", "no", "cancel", "never": return .deny
        default: return nil
        }
    }
}

/// Remembers what was allowed. Nothing is allowed until the user says so.
final class PermissionStore {
    private let settings: UserDefaults
    private var session: Set<String> = []
    private var once: Set<String> = []
    private static let name = "alwaysAllowed"

    init(settings: UserDefaults = .standard) { self.settings = settings }

    /// Key to title of everything that is always allowed.
    var always: [String: String] { settings.dictionary(forKey: PermissionStore.name) as? [String: String] ?? [:] }

    func isAllowed(_ target: AccessTarget) -> Bool {
        if !target.canRemember { return once.remove(target.key) != nil }
        return session.contains(target.key) || always[target.key] != nil
    }

    func record(_ answer: PermissionAnswer, for target: AccessTarget) {
        guard answer != .deny else { return }
        guard target.canRemember else { once.insert(target.key); return }
        if answer == .allow { session.insert(target.key); return }
        var all = always
        // A routine that was edited replaces its earlier permission.
        let parts = target.key.components(separatedBy: "|")
        if parts[0] == "routine", parts.count > 1 {
            all = all.filter { !$0.key.hasPrefix("routine|" + parts[1] + "|") }
        }
        all[target.key] = target.title
        settings.set(all, forKey: PermissionStore.name)
    }

    func forget(_ key: String) {
        session.remove(key)
        var all = always
        all[key] = nil
        settings.set(all, forKey: PermissionStore.name)
    }

    func forgetAll() {
        session = []
        once = []
        settings.removeObject(forKey: PermissionStore.name)
    }
}
