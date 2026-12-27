import AppKit

/// A transparent window above everything that lets clicks through.
@MainActor
func makeOverlayPanel(frame: NSRect) -> NSPanel {
    let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .screenSaver
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    return panel
}

/// Draws number tags or the grid over the screen.
@MainActor
final class MarkOverlay {
    struct Tag { let text: String; let frame: CGRect }

    private var panels: [NSPanel] = []

    /// Frames are in top-left screen coordinates.
    func show(tags: [Tag], boxes: Bool) {
        hide()
        for screen in NSScreen.screens {
            let area = screen.topLeftFrame
            let mine = tags.filter { area.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
                .map { Tag(text: $0.text, frame: $0.frame.offsetBy(dx: -area.minX, dy: -area.minY)) }
            guard !mine.isEmpty else { continue }
            let panel = makeOverlayPanel(frame: screen.frame)
            let view = MarkView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.tags = mine
            view.boxes = boxes
            panel.contentView = view
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }

    func hide() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }
}

private final class MarkView: NSView {
    var tags: [MarkOverlay.Tag] = []
    var boxes = false
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let size: CGFloat = boxes ? 22 : 12
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold), .foregroundColor: NSColor.black]
        for tag in tags {
            if boxes {
                let path = NSBezierPath(rect: tag.frame.insetBy(dx: 1, dy: 1))
                path.lineWidth = 2
                NSColor.systemYellow.setStroke()
                path.stroke()
            }
            let text = tag.text as NSString
            let textSize = text.size(withAttributes: attributes)
            var box = NSRect(x: tag.frame.minX, y: tag.frame.minY, width: textSize.width + 8, height: textSize.height + 2)
            if boxes {
                // Small grid cells: keep the number from covering the target.
                if tag.frame.width > 80 { box.origin = NSPoint(x: tag.frame.midX - box.width / 2, y: tag.frame.midY - box.height / 2) }
            } else {
                box.origin.x = max(0, tag.frame.minX - 4)
                box.origin.y = max(0, tag.frame.minY - 4)
            }
            let shape = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
            NSColor.systemYellow.withAlphaComponent(boxes ? 0.75 : 0.95).setFill()
            shape.fill()
            NSColor.black.withAlphaComponent(0.6).setStroke()
            shape.lineWidth = 1
            shape.stroke()
            text.draw(at: NSPoint(x: box.minX + 4, y: box.minY + 1), withAttributes: attributes)
        }
    }
}

/// Outlines what a permission question is about and dims the rest of the screen.
@MainActor
final class HighlightOverlay {
    private var panels: [NSPanel] = []
    private var shown: CGRect?

    /// `target` is in top-left screen coordinates.
    func show(_ target: CGRect) {
        guard target != shown else { return }
        hide()
        shown = target
        for screen in NSScreen.screens where screen.topLeftFrame.intersects(target) {
            let area = screen.topLeftFrame
            let panel = makeOverlayPanel(frame: screen.frame)
            let view = HighlightView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.target = target.offsetBy(dx: -area.minX, dy: -area.minY)
            panel.contentView = view
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }

    func hide() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
        shown = nil
    }
}

private final class HighlightView: NSView {
    var target = CGRect.zero
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let whole = NSRect(origin: .zero, size: frame.size)
        // Keep the outline on screen for windows that fill it.
        let ring = target.insetBy(dx: -5, dy: -5).intersection(whole.insetBy(dx: 3, dy: 3))
        guard !ring.isNull else { return }
        let outline = NSBezierPath(roundedRect: ring, xRadius: 8, yRadius: 8)
        let shade = NSBezierPath(rect: whole)
        shade.append(outline)
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.35).setFill()
        shade.fill()
        NSColor.systemOrange.setStroke()
        outline.lineWidth = 5
        outline.stroke()
    }
}

/// The small status bubble at the top of the screen: what was heard and what was done.
@MainActor
final class StatusBubble {
    enum Mood { case listening, done, unknown, asleep, problem }

    var isEnabled = true { didSet { if !isEnabled { panel.orderOut(nil) } } }
    private let panel = makeOverlayPanel(frame: NSRect(x: 0, y: 0, width: 420, height: 40))
    private let dot = NSView(frame: NSRect(x: 16, y: 15, width: 10, height: 10))
    private let label = NSTextField(labelWithString: "")
    private var fadeTimer: Timer?

    init() {
        let background = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 420, height: 40))
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 20
        background.layer?.masksToBounds = true
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 5
        label.frame = NSRect(x: 36, y: 10, width: 368, height: 20)
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingHead
        background.addSubview(dot)
        background.addSubview(label)
        panel.contentView = background
    }

    func hide() {
        fadeTimer?.invalidate()
        panel.orderOut(nil)
    }

    func show(_ text: String, _ mood: Mood, for seconds: Double = 2.5) {
        guard isEnabled || mood == .problem else { return }
        label.stringValue = text
        let color: NSColor
        switch mood {
        case .listening: color = .systemBlue
        case .done: color = .systemGreen
        case .unknown: color = .systemOrange
        case .asleep: color = .systemGray
        case .problem: color = .systemRed
        }
        dot.layer?.backgroundColor = color.cgColor
        if let area = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.midX - 210, y: area.maxY - 52))
        }
        panel.orderFrontRegardless()
        fadeTimer?.invalidate()
        fadeTimer = after(seconds) { [weak self] in self?.panel.orderOut(nil) }
    }
}
