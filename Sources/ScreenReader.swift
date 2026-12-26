import AppKit
import ApplicationServices

/// Something on screen that can be clicked.
struct ScreenItem: Sendable {
    let name: String
    let frame: CGRect
    /// False for plain text: it can be clicked by name, but gets no number.
    let numbered: Bool
}

/// Finds buttons, links and fields in the front app through macOS Accessibility.
enum ScreenReader {
    private static let queue = DispatchQueue(label: "hand.screen-reader", qos: .userInitiated)
    private static let chromium: Set<String> = [
        "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser",
        "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "org.chromium.Chromium"]
    @MainActor private static var prepared: Set<pid_t> = []

    private static let clickable: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXMenuItem",
        "AXMenuBarItem", "AXTextField", "AXTextArea", "AXComboBox", "AXDisclosureTriangle", "AXSlider",
        "AXTab", "AXRow", "AXDockItem", "AXSwitch", "AXColorWell", "AXIncrementor"]
    private static let named: Set<String> = ["AXStaticText", "AXImage", "AXCell", "AXHeading"]

    /// Browsers and Electron apps only describe their contents once asked. Returns true the first time.
    @MainActor @discardableResult
    static func prepare(_ app: NSRunningApplication) -> Bool {
        guard AXIsProcessTrusted(), prepared.insert(app.processIdentifier).inserted else { return false }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.5)
        AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        if let id = app.bundleIdentifier, chromium.contains(id) {
            AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
        return true
    }

    @MainActor
    static func items(in app: NSRunningApplication, _ done: @escaping @MainActor ([ScreenItem]) -> Void) {
        let wait = prepare(app) ? 0.8 : 0
        let pid = app.processIdentifier
        queue.asyncAfter(deadline: .now() + wait) {
            var scan = Scan()
            scan.run(pid: pid)
            let found = scan.items
            DispatchQueue.main.async { MainActor.assumeIsolated { done(found) } }
        }
    }

    // MARK: What a command would act on

    private static let otherBrowsers: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "org.mozilla.firefox", "com.google.Chrome.canary",
        "com.google.Chrome.beta", "com.microsoft.edgemac.Beta", "com.brave.Browser.beta", "ai.perplexity.comet",
        "com.openai.atlas", "company.thebrowser.dia", "com.duckduckgo.macos.browser", "app.zen-browser.zen"]

    static func isBrowser(_ id: String) -> Bool { chromium.contains(id) || otherBrowsers.contains(id) }

    /// The app, or for a browser the website, that is in front in `app`.
    @MainActor
    static func target(of app: NSRunningApplication, _ done: @escaping @MainActor (AccessTarget) -> Void) {
        let id = app.bundleIdentifier ?? "path:" + (app.bundleURL?.path ?? "unknown")
        let name = app.localizedName ?? id
        guard isBrowser(id) else { done(.app(id: id, name: name)); return }
        prepare(app)
        let pid = app.processIdentifier
        queue.async {
            // A browser that was just asked to describe its page needs a moment.
            var url = pageURL(of: pid)
            for _ in 0..<4 where url == nil {
                usleep(300_000)
                url = pageURL(of: pid)
            }
            let found = AccessTarget.page(url, browserID: id, browserName: name)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(found) } }
        }
    }

    /// Address of the page in the front window: the nearest web area to the top of the window.
    private static func pageURL(of pid: pid_t) -> URL? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let window = Scan.element(app, "AXFocusedWindow") else { return nil }
        var level = [window], visited = 0
        let deadline = Date().addingTimeInterval(1)
        while !level.isEmpty {
            var below: [AXUIElement] = []
            for element in level {
                visited += 1
                guard visited < 1500, Date() < deadline else { return nil }
                var role: CFTypeRef?
                AXUIElementCopyAttributeValue(element, "AXRole" as CFString, &role)
                if role as? String == "AXWebArea" {
                    var value: CFTypeRef?
                    AXUIElementCopyAttributeValue(element, "AXURL" as CFString, &value)
                    return value as? URL
                }
                below += Scan.elements(element, "AXChildren")
            }
            level = below
        }
        return nil
    }

    /// The item a spoken name refers to: real controls first, then plain text with that wording.
    static func match(_ name: String, in items: [ScreenItem]) -> ScreenItem? {
        for group in [items.filter(\.numbered), items.filter { !$0.numbered }] {
            if let i = NameMatcher.best(name, in: group.map(\.name)) { return group[i] }
        }
        return nil
    }

    /// What to point out while asking for permission.
    enum Spot: Sendable { case named(String), at(CGPoint), focusedField, window }

    /// Frame of a spot, or of the app's front window if the spot itself cannot be found.
    @MainActor
    static func frame(of spot: Spot, in pid: pid_t, _ done: @escaping @MainActor (CGRect?) -> Void) {
        queue.async {
            let window = windowFrame(of: pid)
            var found: CGRect?
            switch spot {
            case .named(let name):
                var scan = Scan()
                scan.run(pid: pid)
                found = match(name, in: scan.items)?.frame
            case .at(let point):
                let everything = AXUIElementCreateSystemWide()
                AXUIElementSetMessagingTimeout(everything, 0.5)
                var element: AXUIElement?
                if AXUIElementCopyElementAtPosition(everything, Float(point.x), Float(point.y), &element) == .success, let element {
                    found = Node(element).frame
                }
            case .focusedField:
                let app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app, 0.5)
                if let field = Scan.element(app, "AXFocusedUIElement"), let frame = Node(field).frame {
                    let visible = frame.intersection(window ?? frame)
                    if !visible.isNull { found = visible }
                }
            case .window: break
            }
            if let frame = found, frame.width < 4 || frame.height < 4 { found = nil }
            let result = found ?? window
            DispatchQueue.main.async { MainActor.assumeIsolated { done(result) } }
        }
    }

    /// Process that owns whatever is under a point, which may not be the front app.
    @MainActor
    static func owner(at point: CGPoint, _ done: @escaping @MainActor (pid_t?) -> Void) {
        queue.async {
            let everything = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(everything, 0.5)
            var element: AXUIElement?
            var pid: pid_t = 0
            var found: pid_t?
            if AXUIElementCopyElementAtPosition(everything, Float(point.x), Float(point.y), &element) == .success,
               let element, AXUIElementGetPid(element, &pid) == .success { found = pid }
            let result = found
            DispatchQueue.main.async { MainActor.assumeIsolated { done(result) } }
        }
    }

    /// Presses the red close button of every window of an app.
    static func closeWindows(of pid: pid_t) {
        queue.async {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.5)
            for window in Scan.elements(app, "AXWindows") {
                if let button = Scan.element(window, "AXCloseButton") { AXUIElementPerformAction(button, "AXPress" as CFString) }
            }
        }
    }

    /// Frame of the front window, if the app reports one.
    static func windowFrame(of pid: pid_t) -> CGRect? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let window = Scan.element(app, "AXFocusedWindow") else { return nil }
        return Node(window).frame
    }

    /// The attributes of one element, read in a single round trip.
    private struct Node {
        var role = "", label = "", frame: CGRect?, children: [AXUIElement] = [], selected = false

        private static let attributes = [
            "AXRole", "AXTitle", "AXDescription", "AXValue", "AXPlaceholderValue",
            "AXPosition", "AXSize", "AXChildren", "AXSelected"]

        init(_ element: AXUIElement) {
            var raw: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(
                element, Node.attributes as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &raw) == .success,
                let values = raw as? [AnyObject], values.count == Node.attributes.count else { return }
            role = values[0] as? String ?? ""
            let texts = [values[1] as? String, values[2] as? String,
                         role == "AXStaticText" || role == "AXPopUpButton" ? values[3] as? String : nil,
                         values[4] as? String]
            label = texts.compactMap { $0 }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? ""
            var origin = CGPoint.zero, size = CGSize.zero
            if Node.read(values[5], .cgPoint, &origin), Node.read(values[6], .cgSize, &size) {
                frame = CGRect(origin: origin, size: size)
            }
            children = values[7] as? [AXUIElement] ?? []
            selected = values[8] as? Bool ?? false
        }

        private static func read<T>(_ value: AnyObject, _ type: AXValueType, _ out: inout T) -> Bool {
            guard CFGetTypeID(value) == AXValueGetTypeID() else { return false }
            return AXValueGetValue(value as! AXValue, type, &out)
        }
    }

    private struct Scan {
        var items: [ScreenItem] = []
        private let deadline = Date().addingTimeInterval(2.5)
        private var visited = 0

        static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &value) == .success,
                  let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return (value as! AXUIElement)
        }

        static func elements(_ parent: AXUIElement, _ attribute: String) -> [AXUIElement] {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &value) == .success else { return [] }
            return value as? [AXUIElement] ?? []
        }

        mutating func run(pid: pid_t) {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.5)

            // The menu bar, plus the contents of a menu that is open.
            if let bar = Scan.element(app, "AXMenuBar") {
                for item in Scan.elements(bar, "AXChildren") {
                    let node = Node(item)
                    if let frame = node.frame, !node.label.isEmpty {
                        items.append(ScreenItem(name: node.label, frame: frame, numbered: true))
                    }
                    if node.selected { for menu in node.children { _ = walk(menu, clip: .infinite, depth: 0) } }
                }
            }
            if let window = Scan.element(app, "AXFocusedWindow") ?? Scan.elements(app, "AXWindows").first {
                _ = walk(window, clip: Node(window).frame ?? .infinite, depth: 0)
            }
            removeDuplicates()
        }

        /// Collects items below an element and returns the first text found, which names unlabelled parents.
        private mutating func walk(_ element: AXUIElement, clip: CGRect, depth: Int) -> String {
            visited += 1
            guard depth < 60, visited < 8000, Date() < deadline else { return "" }
            let node = Node(element)
            var clip = node.role == "AXMenu" ? CGRect.infinite : clip
            if let frame = node.frame, frame.width > 0, frame.height > 0 {
                guard frame.intersects(clip) else { return "" }
                // Content scrolled out of view must not get a number.
                if node.role == "AXScrollArea" || node.role == "AXWebArea" { clip = clip.intersection(frame) }
            }
            var children = node.children
            if ["AXTable", "AXOutline", "AXList"].contains(node.role) {
                // Long lists: only look at the rows on screen.
                let visible = Scan.elements(element, "AXVisibleRows")
                if !visible.isEmpty { children = visible }
            }

            // Reserve the parent's place so numbers follow reading order.
            let place = items.count
            var firstText = node.label
            for child in children {
                let text = walk(child, clip: clip, depth: depth + 1)
                if firstText.isEmpty { firstText = text }
            }

            if let frame = node.frame?.intersection(clip), !frame.isNull, frame.width >= 6, frame.height >= 6 {
                if ScreenReader.clickable.contains(node.role) {
                    items.insert(ScreenItem(name: firstText, frame: frame, numbered: true), at: place)
                } else if ScreenReader.named.contains(node.role), !node.label.isEmpty {
                    items.append(ScreenItem(name: node.label, frame: frame, numbered: false))
                }
            }
            return firstText
        }

        private mutating func removeDuplicates() {
            var seen = Set<String>()
            items = items.filter { item in
                guard item.numbered else { return true }
                return seen.insert("\(Int(item.frame.midX / 8)),\(Int(item.frame.midY / 8))").inserted
            }
        }
    }
}
