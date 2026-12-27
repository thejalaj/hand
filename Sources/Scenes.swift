import Foundation

// What the games look like, as plain descriptions of marks at a moment in time. `Stage` draws them.

struct Mark {
    enum Kind { case text(String), circle, ring, box, line([CGPoint], closed: Bool) }
    var kind: Kind
    var at: CGPoint = .zero
    /// Font size, or diameter, or side.
    var size: CGFloat
    var ink = Ink.white
    var alpha: CGFloat = 1
    /// In degrees.
    var turn: CGFloat = 0
}

struct Scene {
    /// How much the screen behind is darkened.
    var dim: CGFloat = 0.55
    /// Nil stays until replaced.
    var duration: Double?
    var marks: (CGSize, Double) -> [Mark]
}

enum Scenes {
    // MARK: Helpers

    static func ease(_ t: Double, _ start: Double, _ length: Double) -> CGFloat {
        let x = min(max((t - start) / length, 0), 1)
        return CGFloat(1 - pow(1 - x, 3))
    }

    /// Grows past full size, then settles.
    static func pop(_ t: Double, _ start: Double) -> CGFloat {
        let x = min(max((t - start) / 0.35, 0), 1)
        let wobble = sin(x * Double.pi) * 0.25
        return CGFloat(x + wobble)
    }

    private static func at(_ s: CGSize, _ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: s.width * x, y: s.height * y) }

    private static func words(_ text: String, _ s: CGSize, _ y: CGFloat, _ size: CGFloat, ink: Ink = .white, alpha: CGFloat = 1) -> Mark {
        Mark(kind: .text(text), at: at(s, 0.5, y), size: s.height * size, ink: ink, alpha: alpha)
    }

    static func noise(_ n: Int) -> Double {
        let x = sin(Double(n) * 12.9898) * 43758.5453
        return x - x.rounded(.down)
    }

    static func confetti(_ s: CGSize, _ t: Double, from: CGPoint, count: Int = 110) -> [Mark] {
        guard t > 0, t < 2.6 else { return [] }
        let inks: [Ink] = [.red, .orange, .yellow, .green, .blue, .purple, .pink]
        return (0..<count).map { i in
            let angle: Double = noise(i) * 2 * Double.pi
            let height = Double(s.height)
            let speed: Double = (0.35 + 0.9 * noise(i + 500)) * height
            let drag: Double = (1 - exp(-2.2 * t)) / 2.2
            let reach: Double = speed * drag
            let fall: Double = 0.32 * height * t * t
            let x: Double = Double(from.x) + cos(angle) * reach
            let y: Double = Double(from.y) + sin(angle) * reach + fall
            let size: Double = height * (0.009 + 0.010 * noise(i + 900))
            let alpha: Double = min(1, (2.6 - t) / 0.7)
            let turn: Double = t * 400 * (noise(i + 70) - 0.5)
            return Mark(kind: .box, at: CGPoint(x: x, y: y), size: CGFloat(size), ink: inks[i % inks.count], alpha: CGFloat(alpha), turn: CGFloat(turn))
        }
    }

    // MARK: Tricks

    static func highFive() -> Scene {
        Scene(dim: 0.35, duration: 2.6) { s, t in
            let hit = 0.4
            let come = CGFloat(pow(min(t / hit, 1), 3))
            let x = 1.2 - 0.7 * come, y = 1.2 - 0.72 * come
            let since: Double = t - hit
            let ring: Double = exp(-7 * since) * cos(26 * since)
            let bounce: CGFloat = since < 0 ? 0.55 + 0.45 * come : 1 + 0.28 * CGFloat(ring)
            let gone = CGFloat(min(1, max(0, (2.6 - t) / 0.4)))
            var marks = [Mark(kind: .text("✋"), at: at(s, x, y), size: s.height * 0.42 * bounce, alpha: gone, turn: 25 * (1 - come))]
            if t > hit {
                marks += confetti(s, t - hit, from: at(s, 0.5, 0.48))
                marks.append(words("HIGH FIVE!", s, 0.84, 0.10 * pop(t, hit), ink: .yellow, alpha: gone))
            }
            return marks
        }
    }

    static func coin(heads: Bool) -> Scene {
        Scene(duration: 3.6) { s, t in
            let air = min(t / 1.3, 1)
            let height = CGFloat(4 * air * (1 - air)) * 0.38
            var marks = [Mark(kind: .text("🪙"), at: at(s, 0.5, 0.5 - height), size: s.height * 0.24, turn: CGFloat(air * 1080))]
            if t > 1.3 { marks.append(words(heads ? "HEADS!" : "TAILS!", s, 0.76, 0.12 * pop(t, 1.3), ink: .yellow)) }
            return marks
        }
    }

    static func dice(_ face: Int) -> Scene {
        Scene(duration: 3.4) { s, t in
            let rolling = t < 1.1
            let shown = rolling ? 1 + Int(noise(Int(t / 0.08)) * 6) % 6 : face
            let side = s.height * 0.30 * (rolling ? 1 : 0.8 + 0.2 * pop(t, 1.1)), center = at(s, 0.5, 0.45)
            var marks = [Mark(kind: .box, at: center, size: side, ink: .white)]
            let spots: [Int: [(CGFloat, CGFloat)]] = [
                1: [(0, 0)], 2: [(-1, -1), (1, 1)], 3: [(-1, -1), (0, 0), (1, 1)], 4: [(-1, -1), (1, -1), (-1, 1), (1, 1)],
                5: [(-1, -1), (1, -1), (0, 0), (-1, 1), (1, 1)], 6: [(-1, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (1, 1)]]
            for (x, y) in spots[shown] ?? [] {
                marks.append(Mark(kind: .circle, at: CGPoint(x: center.x + x * side * 0.27, y: center.y + y * side * 0.27), size: side * 0.18, ink: .black))
            }
            if !rolling { marks.append(words("You rolled \(face)", s, 0.76, 0.08 * pop(t, 1.1), ink: .yellow)) }
            return marks
        }
    }

    static func number(_ n: Int, top: Int) -> Scene {
        Scene(duration: 3.4) { s, t in
            let rolling = t < 1.0
            let shown = rolling ? 1 + Int(noise(Int(t / 0.06)) * Double(top)) % top : n
            return [words("Between 1 and \(top)", s, 0.25, 0.045),
                    words(String(shown), s, 0.5, 0.28 * (rolling ? 0.8 : 0.8 + 0.2 * pop(t, 1.0)), ink: rolling ? .white : .yellow)]
        }
    }

    static func joke(_ joke: Joke) -> Scene {
        Scene(duration: 8) { s, t in
            var marks = [words(joke.setup, s, 0.36, 0.062, alpha: ease(t, 0, 0.4))]
            if t > 2.8 {
                marks.append(words(joke.punchline, s, 0.55, 0.062, ink: .yellow, alpha: ease(t, 2.8, 0.3)))
                marks.append(Mark(kind: .text("😂"), at: at(s, 0.5, 0.76), size: s.height * 0.14 * pop(t, 2.9), turn: CGFloat(sin(t * 9) * 9)))
            }
            return marks
        }
    }

    static func note(_ text: String, _ emoji: String) -> Scene {
        Scene(dim: 0.35, duration: 2.2) { s, t in
            [Mark(kind: .text(emoji), at: at(s, 0.5, 0.4), size: s.height * 0.2 * pop(t, 0)), words(text, s, 0.64, 0.07, ink: .yellow, alpha: ease(t, 0.2, 0.3))]
        }
    }

    // MARK: Games

    static func rockPaperScissors(_ game: RockPaperScissors) -> Scene {
        Scene { s, t in
            let hint = words("Say rock, paper or scissors. Say “stop” to finish", s, 0.92, 0.032, alpha: 0.8)
            guard let last = game.last else {
                return [words("Rock, paper or scissors?", s, 0.25, 0.085, ink: .yellow),
                        words("✊  ✋  ✌️", s, 0.52, 0.17), hint]
            }
            let reveal = 1.0, shown = t >= reveal
            let pump = shown ? 0 : CGFloat(abs(sin(t * 3 * Double.pi))) * 0.09
            let size = s.height * 0.26 * (shown ? 0.85 + 0.15 * pop(t, reveal) : 0.85)
            var marks = [Mark(kind: .text(shown ? last.you.emoji : "✊"), at: at(s, 0.32, 0.45 - pump), size: size),
                         Mark(kind: .text(shown ? last.hand.emoji : "✊"), at: at(s, 0.68, 0.45 - pump), size: size), hint]
            for (name, x) in [("You", CGFloat(0.32)), ("Hand", 0.68)] { marks.append(Mark(kind: .text(name), at: at(s, x, 0.67), size: s.height * 0.04)) }
            if shown {
                marks.append(words(game.verdict, s, 0.18, 0.065 * pop(t, reveal), ink: .yellow))
                marks.append(words("\(game.you) : \(game.hand)", s, 0.80, 0.08))
                if last.you.beats(last.hand) { marks += confetti(s, t - reveal, from: at(s, 0.32, 0.45), count: 60) }
            }
            return marks
        }
    }

    static func racer(_ game: Racer, startedAgo: Double, best: Double?) -> Scene {
        Scene(dim: 0.5) { s, t in
            var marks = [words("Say the numbers!   \(Racer.total - game.cleared) left   " + String(format: "%.1f s", startedAgo + t), s, 0.06, 0.045, ink: .yellow)]
            if let best { marks.append(words(String(format: "Best %.1f s", best), s, 0.95, 0.03, alpha: 0.8)) }
            let inks: [Ink] = [.red, .orange, .green, .blue, .purple, .pink]
            for (number, cell) in game.live.sorted(by: { $0.key < $1.key }) {
                let column = CGFloat(cell % Racer.columns), row = CGFloat(cell / Racer.columns)
                let spot = at(s, (column + 0.5) / CGFloat(Racer.columns), 0.14 + (row + 0.5) * 0.25)
                let size = s.height * (0.15 + 0.008 * CGFloat(sin(t * 5 + Double(number))))
                marks.append(Mark(kind: .circle, at: spot, size: size, ink: inks[number % inks.count]))
                marks.append(Mark(kind: .text(String(number)), at: spot, size: size * 0.55))
            }
            return marks
        }
    }

    static func racerDone(seconds: Double, isBest: Bool) -> Scene {
        Scene(duration: 5) { s, t in
            confetti(s, t, from: at(s, 0.5, 0.45)) + [
                words(String(format: "%.1f seconds!", seconds), s, 0.42, 0.13 * pop(t, 0), ink: .yellow),
                words(isBest ? "New best! Your voice has wheels 🏎️" : "Say “voice racer” to try again", s, 0.62, 0.045)]
        }
    }

    static func simon(_ game: Simon) -> Scene {
        Scene { s, t in
            let left = CGFloat(max(0, 1 - t / game.limit)), y = s.height * 0.70
            return [words(game.order, s, 0.42, 0.085 * (0.85 + 0.15 * pop(t, 0)), ink: .yellow),
                    Mark(kind: .line([CGPoint(x: s.width * (0.5 - 0.25 * left), y: y), CGPoint(x: s.width * (0.5 + 0.25 * left), y: y)], closed: false),
                         size: 10, ink: left < 0.35 ? .red : .green),
                    words("Score \(game.score)", s, 0.16, 0.05),
                    words("Only obey when Simon says. Otherwise stay quiet!", s, 0.90, 0.032, alpha: 0.8)]
        }
    }

    static func simonOver(_ game: Simon, best: Int) -> Scene {
        Scene(duration: 5) { s, t in
            [Mark(kind: .text("🙈"), at: at(s, 0.5, 0.25), size: s.height * 0.16 * pop(t, 0)),
             words(game.ending ?? "", s, 0.46, 0.075, ink: .yellow),
             words("Score \(game.score)   Best \(best)", s, 0.62, 0.055), words("Say “Simon says” to play again", s, 0.76, 0.035, alpha: 0.8)]
        }
    }

    /// Points around a center, given as angle in degrees and distance.
    private static func corners(_ c: CGPoint, _ list: [(Double, CGFloat)]) -> [CGPoint] {
        list.map { angle, distance in
            let radians: Double = angle * Double.pi / 180
            let dx: CGFloat = distance * CGFloat(cos(radians)), dy: CGFloat = distance * CGFloat(sin(radians))
            return CGPoint(x: c.x + dx, y: c.y + dy)
        }
    }

    private static func heart(_ c: CGPoint, _ r: CGFloat) -> [CGPoint] {
        (0..<40).map { i in
            let a: Double = Double(i) / 40 * 2 * Double.pi
            let x: Double = pow(sin(a), 3)
            var y: Double = 13 * cos(a)
            y -= 5 * cos(2 * a)
            y -= 2 * cos(3 * a)
            y -= cos(4 * a)
            return CGPoint(x: c.x + r * CGFloat(x), y: c.y - r * CGFloat(y / 16))
        }
    }

    private static func mark(_ item: Drawing.Item, _ s: CGSize) -> Mark {
        let c = at(s, item.at.x, item.at.y)
        let size: CGFloat = item.size * s.height
        let r: CGFloat = size / 2
        func outline(_ points: [CGPoint]) -> Mark { Mark(kind: .line(points, closed: true), size: 7, ink: item.ink) }
        switch item.kind {
        case .circle: return Mark(kind: .ring, at: c, size: size, ink: item.ink)
        case .square: return outline(corners(c, [(45, r * 1.2), (135, r * 1.2), (225, r * 1.2), (315, r * 1.2)]))
        case .triangle: return outline(corners(c, [(-90, r * 1.1), (30, r * 1.1), (150, r * 1.1)]))
        case .star:
            var tips: [(Double, CGFloat)] = []
            for i in 0..<10 {
                let far: CGFloat = i % 2 == 0 ? 1.1 : 0.45
                tips.append((Double(i) * 36 - 90, r * far))
            }
            return outline(corners(c, tips))
        case .heart: return outline(heart(c, r))
        case .path(let path): return Mark(kind: .line(path.map { at(s, $0.x, $0.y) }, closed: false), size: 9, ink: item.ink)
        case .stamp(let emoji): return Mark(kind: .text(emoji), at: c, size: size * 0.8)
        }
    }

    static func drawing(_ board: Drawing) -> Scene {
        Scene { s, t in
            var marks = board.items.map { mark($0, s) }
            let pulse: Double = 16 + 4 * sin(t * 6)
            marks.append(Mark(kind: .circle, at: at(s, board.pen.x, board.pen.y), size: CGFloat(pulse), ink: board.ink))
            marks.append(words("draw a circle  ·  draw a cat  ·  go left  ·  jump up  ·  make it red  ·  bigger  ·  undo  ·  stop", s, 0.96, 0.026, alpha: 0.8))
            return marks
        }
    }
}
