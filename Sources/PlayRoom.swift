import AppKit

/// Runs the games and tricks. Everything happens on its own see-through layer; no app is ever touched.
@MainActor
final class PlayRoom {
    private enum Game { case rockPaperScissors(RockPaperScissors), racer(Racer, start: Date), simon(Simon), drawing(Drawing) }

    var personality: Personality {
        get { Personality(rawValue: settings.string(forKey: "personality") ?? "") ?? .friendly }
        set { settings.set(newValue.rawValue, forKey: "personality") }
    }

    /// While true, everything heard belongs to the game.
    var isPlaying: Bool { game != nil }
    var isDrawing: Bool { if case .drawing = game { return true } else { return false } }

    /// Says something out loud, after a delay to fit the animation.
    var speak: (String, Double) -> Void = { _, _ in }

    private let settings = UserDefaults.standard
    private lazy var stage = Stage()
    private var game: Game?
    private var jokes = JokeDeck()
    private var random = SystemRandomNumberGenerator()
    private var clock: Timer?
    /// How many numbers of the current sentence were already used, since partial results repeat them.
    private var used = 0
    private var turn = 0

    func say(_ moment: Personality.Moment) -> String { turn += 1; return personality.line(moment, turn: turn) }
    func reply(_ text: String, _ moment: Personality.Moment) -> String { turn += 1; return personality.reply(text, moment, turn: turn) }

    func start(_ play: Play) {
        stop()
        switch play {
        case .rockPaperScissors: show(.rockPaperScissors(RockPaperScissors()))
        case .racer:
            show(.racer(Racer(using: &random), start: Date()))
            clock = after(90) { [weak self] in self?.stop() }
        case .simon: show(.simon(Simon(using: &random)))
        case .draw: show(.drawing(Drawing()))
        case .highFive:
            stage.play(Scenes.highFive())
            speak("High five!", 0.4)
        case .coin:
            let heads = Bool.random()
            stage.play(Scenes.coin(heads: heads))
            speak(heads ? "Heads!" : "Tails!", 1.3)
        case .dice:
            let face = Int.random(in: 1...6)
            stage.play(Scenes.dice(face))
            speak("You rolled \(face)", 1.1)
        case .number(let top):
            let n = Int.random(in: 1...top)
            stage.play(Scenes.number(n, top: top))
            speak(String(n), 1)
        case .joke:
            let joke = jokes.next(using: &random)
            stage.play(Scenes.joke(joke))
            speak(joke.setup, 0.2)
            speak(joke.punchline, 2.8)
        case .personality(let who):
            personality = who
            speak(who.line(.hello, turn: 0), 0.2)
            stage.play(Scenes.note(who.line(.hello, turn: 0), who == .filmy ? "😎" : who == .butler ? "🎩" : who == .sarcastic ? "🙄" : "🙂"))
        }
    }

    func stop() {
        clock?.invalidate()
        clock = nil
        game = nil
        used = 0
        stage.hide()
    }

    /// Words so far. Racer and Simon react at once instead of waiting for silence.
    func hearing(_ text: String) {
        switch game {
        case .racer(var racer, let start):
            let numbers = Racer.numbers(in: text)
            guard numbers.count > used else { return }
            var hit = false
            for number in numbers[used...] where racer.say(number, using: &random) { hit = true }
            used = numbers.count
            guard hit else { return }
            if racer.isOver { finishRacer(Date().timeIntervalSince(start)) } else { show(.racer(racer, start: start)) }
        case .simon(var simon):
            if simon.hear(text, using: &random) { show(.simon(simon)) }
        default: break
        }
    }

    /// A finished sentence. Returns true if it meant something to the game.
    func heard(_ text: String) -> Bool {
        if Play.isQuit(text) { stop(); return true }
        let before = used
        hearing(text)
        let reacted = used > before || !isPlaying
        used = 0
        switch game {
        case .rockPaperScissors(var match):
            guard let move = Move.parse(text), let mine = Move.allCases.randomElement() else { return false }
            match.play(move, against: mine)
            show(.rockPaperScissors(match))
            speak(mine.name + ". " + match.verdict, 1)
            return true
        case .drawing(var board):
            guard board.hear(text) else { return false }
            show(.drawing(board))
            return true
        case .simon: return true
        default: return reacted
        }
    }

    private func show(_ next: Game) {
        game = next
        switch next {
        case .rockPaperScissors(let match): stage.play(Scenes.rockPaperScissors(match))
        case .racer(let racer, let start):
            stage.play(Scenes.racer(racer, startedAgo: Date().timeIntervalSince(start), best: settings.object(forKey: "bestRacer") as? Double))
        case .drawing(let board): stage.play(Scenes.drawing(board))
        case .simon(let simon):
            clock?.invalidate()
            if simon.ending != nil { finishSimon(simon); return }
            stage.play(Scenes.simon(simon))
            clock = after(simon.limit) { [weak self] in
                guard let self, case .simon(var simon) = self.game else { return }
                simon.timeUp(using: &self.random)
                self.show(.simon(simon))
            }
        }
    }

    private func finishRacer(_ seconds: Double) {
        let best = settings.object(forKey: "bestRacer") as? Double
        let isBest = best == nil || seconds < (best ?? 0)
        if isBest { settings.set(seconds, forKey: "bestRacer") }
        stop()
        stage.play(Scenes.racerDone(seconds: seconds, isBest: isBest))
        speak(String(format: "%.1f seconds!", seconds) + (isBest ? " New best!" : ""), 0.2)
    }

    private func finishSimon(_ simon: Simon) {
        let best = max(settings.integer(forKey: "bestSimon"), simon.score)
        settings.set(best, forKey: "bestSimon")
        stop()
        stage.play(Scenes.simonOver(simon, best: best))
        speak((simon.ending ?? "") + ". You scored \(simon.score)", 0.2)
    }
}

/// Draws a scene over the main screen. Clicks pass through it.
@MainActor
private final class Stage {
    private var panel: NSPanel?
    private var timer: Timer?

    func play(_ scene: Scene) {
        guard let screen = NSScreen.main else { return }
        let panel = self.panel ?? makeOverlayPanel(frame: screen.frame)
        self.panel = panel
        let view = StageView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.scene = scene
        panel.contentView = view
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: scene.duration == nil ? 1.0 / 30 : 1.0 / 60, repeats: true) { [weak self, weak view] _ in
            MainActor.assumeIsolated {
                guard let self, let view else { return }
                if let duration = scene.duration, view.time > duration { self.hide() } else { view.needsDisplay = true }
            }
        }
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil // a screen-sized picture is a lot of memory to keep
    }
}

private final class StageView: NSView {
    var scene: Scene?
    private let start = Date()
    var time: Double { Date().timeIntervalSince(start) }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let scene else { return }
        NSColor.black.withAlphaComponent(scene.dim).setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: frame.size)).fill()
        for mark in scene.marks(frame.size, time) where mark.size > 0.5 && mark.alpha > 0.01 { draw(mark) }
    }

    private func draw(_ mark: Mark) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let color = StageView.color(mark.ink).withAlphaComponent(mark.alpha)
        color.setFill()
        color.setStroke()
        if case .line(let points, let closed) = mark.kind {
            guard let first = points.first else { return }
            let path = NSBezierPath()
            path.move(to: first)
            for point in points.dropFirst() { path.line(to: point) }
            if closed { path.close() }
            path.lineWidth = mark.size
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
            return
        }
        // Turn around the mark's own center.
        let transform = NSAffineTransform()
        transform.translateX(by: mark.at.x, yBy: mark.at.y)
        transform.rotate(byDegrees: mark.turn)
        transform.concat()
        let square = NSRect(x: -mark.size / 2, y: -mark.size / 2, width: mark.size, height: mark.size)
        switch mark.kind {
        case .circle: NSBezierPath(ovalIn: square).fill()
        case .ring:
            let ring = NSBezierPath(ovalIn: square)
            ring.lineWidth = 7
            ring.stroke()
        case .box: NSBezierPath(roundedRect: square, xRadius: mark.size * 0.12, yRadius: mark.size * 0.12).fill()
        case .text(let string):
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: mark.size, weight: .bold), .foregroundColor: color, .paragraphStyle: style]
            let text = NSAttributedString(string: string, attributes: attributes)
            let width = frame.width * 0.86
            let needed = text.boundingRect(with: NSSize(width: width, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading])
            text.draw(with: NSRect(x: -width / 2, y: -needed.height / 2, width: width, height: needed.height),
                      options: [.usesLineFragmentOrigin, .usesFontLeading])
        case .line: break
        }
    }

    private static func color(_ ink: Ink) -> NSColor {
        switch ink {
        case .white: return .white
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .pink: return .systemPink
        case .black: return .black
        }
    }
}
