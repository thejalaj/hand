import CoreGraphics
import Foundation

/// Watches for fn + H. Normal app shortcuts cannot include the fn key, so this looks at key presses
/// directly, which needs the Accessibility permission. Every other key is passed on untouched and never stored.
enum HotKey {
    private static var tap: CFMachPort?
    private static var isDown = false
    private static var action: @Sendable () -> Void = {}
    private static let keyH: Int64 = 4

    /// Returns false if macOS has not allowed it yet.
    static func start(_ pressed: @escaping @Sendable () -> Void) -> Bool {
        if tap != nil { return true }
        action = pressed
        let events: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: events,
            callback: { _, type, event, _ in HotKey.handle(type, event) ? nil : Unmanaged.passUnretained(event) },
            userInfo: nil) else { return false }
        tap = port
        // Its own thread, so typing never waits for the rest of the app.
        let thread = Thread {
            guard let port = HotKey.tap else { return }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0), .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        thread.name = "hand.hotkey"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    /// True if the event was fn + H and should go no further.
    private static func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard event.getIntegerValueField(.keyboardEventKeycode) == keyH else { return false }
        if type == .keyUp {
            defer { isDown = false }
            return isDown
        }
        let others: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
        guard event.flags.contains(.maskSecondaryFn), event.flags.isDisjoint(with: others) else { return false }
        if !isDown { action() } // Holding the keys counts once.
        isDown = true
        return true
    }
}
