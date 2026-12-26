import AppKit
import CoreGraphics

/// Sends mouse, keyboard and media-key events to the Mac.
/// Positions are in global screen points with the origin at the top left of the main display.
@MainActor
enum Input {
    private static var held = false
    private static var autoScrollTimer: Timer?
    private static var autoScrollSpeed = 3.0
    private static var autoScrollDirection = Direction.down

    static var isAutoScrolling: Bool { autoScrollTimer != nil }
    static var isHolding: Bool { held }

    static var mousePosition: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    // MARK: Mouse

    static func move(to point: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: held ? .leftMouseDragged : .mouseMoved,
                mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
    }

    static func moveBy(_ direction: Direction, _ distance: Int) {
        var p = mousePosition
        let d = CGFloat(distance)
        switch direction {
        case .up: p.y -= d
        case .down: p.y += d
        case .left: p.x -= d
        case .right: p.x += d
        }
        // Stay on a display: without this the pointer could be sent off screen.
        let bounds = NSScreen.screens.map { $0.topLeftFrame }.reduce(CGRect.null) { $0.union($1) }
        p.x = min(max(p.x, bounds.minX), bounds.maxX - 1)
        p.y = min(max(p.y, bounds.minY), bounds.maxY - 1)
        move(to: p)
    }

    static func click(_ kind: ClickKind, at point: CGPoint? = nil) {
        if held { releaseMouse() }
        let p = point ?? mousePosition
        if point != nil { move(to: p) }
        let right = kind == .right
        for n in 1...(kind == .double ? 2 : 1) {
            for type in right ? [CGEventType.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp] {
                let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p,
                                    mouseButton: right ? .right : .left)
                event?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    static func holdMouse() {
        held = true
        CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: mousePosition,
                mouseButton: .left)?.post(tap: .cghidEventTap)
    }

    static func releaseMouse() {
        guard held else { return }
        held = false
        CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: mousePosition,
                mouseButton: .left)?.post(tap: .cghidEventTap)
    }

    // MARK: Scrolling

    private static func scrollBy(_ direction: Direction, _ pixels: Int32) {
        var vertical: Int32 = 0, horizontal: Int32 = 0
        switch direction {
        case .up: vertical = pixels
        case .down: vertical = -pixels
        case .left: horizontal = pixels
        case .right: horizontal = -pixels
        }
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                wheel1: vertical, wheel2: horizontal, wheel3: 0)?.post(tap: .cghidEventTap)
    }

    /// One step is about half a window. Sent in small pieces so it looks smooth.
    static func scroll(_ direction: Direction, _ steps: Double) {
        stopAutoScroll()
        let total = 400 * steps, pieces = max(8, Int(12 * min(steps, 5)))
        for i in 0..<pieces {
            after(Double(i) * 0.016) { scrollBy(direction, Int32(total / Double(pieces))) }
        }
    }

    static func autoScroll(_ direction: Direction) {
        stopAutoScroll()
        autoScrollDirection = direction
        autoScrollSpeed = 3
        autoScrollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { _ in
            MainActor.assumeIsolated { scrollBy(autoScrollDirection, Int32(autoScrollSpeed)) }
        }
    }

    static func changeAutoScrollSpeed(faster: Bool) -> Bool {
        guard autoScrollTimer != nil else { return false }
        autoScrollSpeed = faster ? min(autoScrollSpeed * 1.7, 40) : max(autoScrollSpeed / 1.7, 1)
        return true
    }

    static func stopAutoScroll() {
        autoScrollTimer?.invalidate()
        autoScrollTimer = nil
    }

    // MARK: Keyboard

    static func press(_ combo: KeyCombo, times: Int = 1) {
        guard let code = KeyCodes.code(for: combo.key) else { return }
        var flags: CGEventFlags = []
        if combo.mods.contains(.command) { flags.insert(.maskCommand) }
        if combo.mods.contains(.shift) { flags.insert(.maskShift) }
        if combo.mods.contains(.option) { flags.insert(.maskAlternate) }
        if combo.mods.contains(.control) { flags.insert(.maskControl) }
        for _ in 0..<times {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
                event?.flags = flags
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    /// Types any text, whatever the keyboard layout.
    static func type(_ text: String) {
        var chunk: [UniChar] = []
        func send() {
            guard !chunk.isEmpty else { return }
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                event?.post(tap: .cghidEventTap)
            }
            usleep(4000) // Some apps drop characters that arrive too quickly.
            chunk = []
        }
        for character in text {
            let units = Array(String(character).utf16)
            if chunk.count + units.count > 16 { send() }
            chunk += units
        }
        send()
    }

    // MARK: Volume and media keys

    static func media(_ key: MediaKey, times: Int) {
        let code: Int
        switch key {
        case .volumeUp: code = 0
        case .volumeDown: code = 1
        case .mute: code = 7
        case .playPause: code = 16
        case .next: code = 17
        case .previous: code = 18
        }
        for _ in 0..<times {
            for state in [0xA, 0xB] { // key down, key up
                NSEvent.otherEvent(
                    with: .systemDefined, location: .zero,
                    modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)), timestamp: 0,
                    windowNumber: 0, context: nil, subtype: 8, data1: (code << 16) | (state << 8), data2: -1
                )?.cgEvent?.post(tap: .cghidEventTap)
            }
        }
    }
}

extension NSScreen {
    /// AppKit measures from the bottom left; mouse events and accessibility measure from the top left.
    var topLeftFrame: CGRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? frame.height
        return CGRect(x: frame.minX, y: mainHeight - frame.maxY, width: frame.width, height: frame.height)
    }
}
