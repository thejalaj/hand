import Foundation

// Games, tricks, jokes and personalities. Pure logic: no macOS APIs, so it is easy to test.

enum Play: Equatable {
    case rockPaperScissors, racer, simon, draw
    case highFive, coin, dice, number(Int), joke
    case personality(Personality)

    static func parse(_ phrase: String) -> Play? {
        if let play = phrases[phrase] { return play }
        // "pick a number between 1 and 10", "pick a number up to 50"
        if phrase.hasPrefix("pick number "), let last = phrase.split(separator: " ").last,
           let top = Int(last) ?? CommandParser.number([String(last)]), top >= 2, top <= 9999 { return .number(top) }
        return nil
    }

    private static let phrases: [String: Play] = {
        var map: [String: Play] = [
            "let's play": .rockPaperScissors, "lets play": .rockPaperScissors, "let us play": .rockPaperScissors,
            "racer": .racer, "voice racer": .racer, "simon says": .simon, "high five": .highFive,
            "give me five": .highFive, "give me high five": .highFive, "hi five": .highFive,
            "flip coin": .coin, "toss coin": .coin, "heads or tails": .coin,
            "roll dice": .dice, "roll die": .dice, "throw dice": .dice, "pick number": .number(100),
            "let's draw": .draw, "lets draw": .draw, "start drawing": .draw, "draw something": .draw,
            "joke": .joke, "tell me joke": .joke, "tell joke": .joke, "another joke": .joke, "one more joke": .joke,
            "tell me another joke": .joke, "make me laugh": .joke]
        for name in ["rock paper scissors", "stone paper scissors", "rock paper scissor"] { map[name] = .rockPaperScissors }
        for (name, play) in [("rock paper scissors", Play.rockPaperScissors), ("voice racer", .racer), ("racer", .racer), ("simon says", .simon)] {
            map["play " + name] = play
            map["let's play " + name] = play
            map["lets play " + name] = play
        }
        for who in Personality.allCases {
            for name in who.spoken { map["be " + name] = .personality(who); map["talk like " + name] = .personality(who) }
        }
        return map
    }()

    /// Things that end a game, a drawing or a joke.
    static func isQuit(_ text: String) -> Bool {
        ["stop", "quit", "exit", "stop playing", "stop game", "stop drawing", "end game", "done", "i'm done", "game over"]
            .contains(CommandParser.spokenForm(text))
    }
}

// MARK: - Personalities

enum Personality: String, CaseIterable {
    case friendly, butler, sarcastic, filmy, quiet

    var title: String {
        switch self {
        case .friendly: return "Friendly"
        case .butler: return "Polite Butler"
        case .sarcastic: return "Sarcastic Friend"
        case .filmy: return "Filmy Hero"
        case .quiet: return "Quiet"
        }
    }

    var spoken: [String] {
        switch self {
        case .friendly: return ["friendly", "normal", "yourself"]
        case .butler: return ["butler", "polite"]
        case .sarcastic: return ["sarcastic", "rude"]
        case .filmy: return ["filmy", "filmi", "hero", "film hero"]
        case .quiet: return ["quiet", "boring"]
        }
    }

    enum Moment { case hello, done, confused, bye }

    /// `turn` picks a line, so replies vary.
    func line(_ moment: Moment, turn: Int) -> String {
        let lines: [String]
        switch (self, moment) {
        case (.friendly, .hello): lines = ["Yes? I'm listening", "Hi! What's next?", "Ready when you are"]
        case (.friendly, .done): lines = ["👍"]
        case (.friendly, .confused): lines = ["🤷"]
        case (.friendly, .bye): lines = ["Say “hi hand” when you need me"]
        case (.butler, .hello): lines = ["You called?", "At your service", "How may I assist?"]
        case (.butler, .done): lines = ["Very good.", "As you wish.", "With pleasure."]
        case (.butler, .confused): lines = ["I beg your pardon?", "Forgive me, once more?"]
        case (.butler, .bye): lines = ["I shall wait by the door. Say “hi hand”"]
        case (.sarcastic, .hello): lines = ["Oh, you again", "What now?", "This had better be good"]
        case (.sarcastic, .done): lines = ["You're welcome.", "Wow, hard one.", "Don't clap all at once."]
        case (.sarcastic, .confused): lines = ["Was that English?", "Bold choice of words."]
        case (.sarcastic, .bye): lines = ["Finally, a break. “Hi hand” if you must"]
        case (.filmy, .hello): lines = ["Haazir hoon, boss!", "Bolo boss, kya karna hai?", "Hero aa gaya!"]
        case (.filmy, .done): lines = ["Ho gaya, boss!", "Ek dum first class!", "Hero ka kaam, zero error!"]
        case (.filmy, .confused): lines = ["Samjha nahi, boss.", "Dialogue phir se bolo?"]
        case (.filmy, .bye): lines = ["Interval! “Hi hand” bolo, wapas aa jaunga"]
        case (.quiet, .hello): lines = ["Listening"]
        case (.quiet, .done), (.quiet, .confused): lines = [""]
        case (.quiet, .bye): lines = ["Say “hi hand”"]
        }
        return lines[abs(turn) % lines.count]
    }

    /// A reply with the useful part kept: "Ho gaya, boss! Pressed ⌘C".
    func reply(_ text: String, _ moment: Moment, turn: Int) -> String {
        let line = line(moment, turn: turn)
        return line.isEmpty ? text : line + " " + text
    }
}

// MARK: - Jokes

struct Joke: Equatable { let setup: String, punchline: String }

struct JokeDeck {
    static let all: [Joke] = [
        Joke(setup: "Why did the hand get promoted?", punchline: "It had everything under control."),
        Joke(setup: "Why don't I ever get lost on your Mac?", punchline: "I always know which way to scroll."),
        Joke(setup: "Why did the mouse resign?", punchline: "You started talking to someone else."),
        Joke(setup: "What do you call a hand that writes code?", punchline: "A digital worker."),
        Joke(setup: "Why was the meeting so short?", punchline: "Someone said “stop”, and I listen."),
        Joke(setup: "Why did the browser go to therapy?", punchline: "Too many open tabs, no closure."),
        Joke(setup: "How many tabs is too many?", punchline: "Nobody knows. The laptop always gives up first."),
        Joke(setup: "Why did the developer bring a ladder?", punchline: "The bug was in the top level."),
        Joke(setup: "Why did the bug refuse to leave?", punchline: "Everyone kept calling it a feature."),
        Joke(setup: "What is a programmer's favourite exercise?", punchline: "Running tests. Eventually."),
        Joke(setup: "Why was the password so tired?", punchline: "It had been reset all day."),
        Joke(setup: "Why did the calendar look so worried?", punchline: "Its days were numbered."),
        Joke(setup: "What did one thumb say to the other?", punchline: "I'm in glove with you."),
        Joke(setup: "Why are hands terrible at keeping secrets?", punchline: "They always point it out."),
        Joke(setup: "What is a hand's favourite tree?", punchline: "The palm."),
        Joke(setup: "Why did the fist lose the argument?", punchline: "It wasn't open to ideas."),
        Joke(setup: "Why did the chai skip the meeting?", punchline: "It was already in hot water."),
        Joke(setup: "Why is the samosa so good at interviews?", punchline: "It's well-rounded, with three strong points."),
        Joke(setup: "Why did the Wi-Fi and the laptop break up?", punchline: "There was no connection."),
        Joke(setup: "What did the deadline say to the developer?", punchline: "I'll see you. You won't see me."),
        Joke(setup: "Why did the spreadsheet blush?", punchline: "Someone saw its hidden columns."),
        Joke(setup: "Why did the cricket ball open a bank account?", punchline: "It was tired of being caught short."),
        Joke(setup: "Why does the trash can love your Mac?", punchline: "It never gets emptied, so it's always full of itself."),
        Joke(setup: "I told your Mac a joke yesterday.", punchline: "It's still spinning.")]

    private var order: [Int] = []

    /// Every joke once before any repeats.
    mutating func next<R: RandomNumberGenerator>(using random: inout R) -> Joke {
        if order.isEmpty { order = Array(JokeDeck.all.indices).shuffled(using: &random) }
        return JokeDeck.all[order.removeLast()]
    }
}

// MARK: - Rock paper scissors

enum Move: CaseIterable {
    case rock, paper, scissors

    var emoji: String { self == .rock ? "✊" : self == .paper ? "✋" : "✌️" }
    var name: String { self == .rock ? "Rock" : self == .paper ? "Paper" : "Scissors" }
    func beats(_ other: Move) -> Bool {
        (self == .rock && other == .scissors) || (self == .paper && other == .rock) || (self == .scissors && other == .paper)
    }

    /// The last move named, so "rock... no, paper" plays paper.
    static func parse(_ text: String) -> Move? {
        for word in text.split(whereSeparator: { $0.isWhitespace }).map({ CommandParser.clean(String($0)) }).reversed() {
            switch word {
            case "rock", "rocks", "stone", "roc", "patthar": return .rock
            case "paper", "papers", "kagaz": return .paper
            case "scissors", "scissor", "caesars", "seizures", "kainchi": return .scissors
            default: continue
            }
        }
        return nil
    }
}

struct RockPaperScissors {
    private(set) var you = 0, hand = 0
    private(set) var last: (you: Move, hand: Move)?

    mutating func play(_ move: Move, against other: Move) {
        last = (move, other)
        if move.beats(other) { you += 1 } else if other.beats(move) { hand += 1 }
    }

    var verdict: String {
        guard let last else { return "" }
        if last.you == last.hand { return "Great minds! It's a draw" }
        return last.you.beats(last.hand) ? "You win! I demand a rematch" : "I win! It's all in the wrist"
    }
}

// MARK: - Voice racer

struct Racer {
    static let total = 20, columns = 4, rows = 3
    /// Number on the target to its cell on screen.
    private(set) var live: [Int: Int] = [:]
    private(set) var cleared = 0
    var isOver: Bool { cleared >= Racer.total }

    init<R: RandomNumberGenerator>(using random: inout R) { fill(using: &random) }

    private mutating func fill<R: RandomNumberGenerator>(using random: inout R, avoiding: Int? = nil) {
        while live.count < min(5, Racer.total - cleared) {
            let numbers = (1...9).filter { live[$0] == nil && $0 != avoiding }
            let cells = (0..<(Racer.columns * Racer.rows)).filter { !live.values.contains($0) }
            guard let number = numbers.randomElement(using: &random), let cell = cells.randomElement(using: &random) else { return }
            live[number] = cell
        }
    }

    /// Returns true if the number was a target.
    @discardableResult
    mutating func say<R: RandomNumberGenerator>(_ number: Int, using random: inout R) -> Bool {
        guard live.removeValue(forKey: number) != nil else { return false }
        cleared += 1
        fill(using: &random, avoiding: number)
        return true
    }

    /// Single digits in the order spoken. Speech recognition often joins them, so "3 7" may arrive as "37".
    static func numbers(in text: String) -> [Int] {
        let words = ["one": 1, "won": 1, "two": 2, "to": 2, "too": 2, "three": 3, "tree": 3, "four": 4, "for": 4,
                     "five": 5, "six": 6, "seven": 7, "eight": 8, "ate": 8, "nine": 9]
        return text.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == "-" }).flatMap { word -> [Int] in
            let word = CommandParser.clean(String(word))
            if let number = words[word] { return [number] }
            guard !word.isEmpty, word.allSatisfy({ $0.isASCII && $0.isNumber }) else { return [] }
            return word.compactMap { $0.wholeNumberValue }.filter { $0 > 0 }
        }
    }
}

// MARK: - Simon says

struct Simon {
    static let words = ["banana", "elephant", "rocket", "pizza", "monkey", "tiger", "coffee", "guitar", "dragon", "mango", "samosa", "cricket"]
    private(set) var word = ""
    private(set) var isSimon = true
    private(set) var score = 0
    private(set) var ending: String?

    init<R: RandomNumberGenerator>(using random: inout R) { next(using: &random, first: true) }

    /// Seconds to answer. Speech takes a moment to recognize, so it never gets shorter than 2.4.
    var limit: Double { max(2.4, 4.2 - 0.15 * Double(score)) }
    var order: String { isSimon ? "Simon says: say “\(word)”" : "Say “\(word)”" }

    private mutating func next<R: RandomNumberGenerator>(using random: inout R, first: Bool = false) {
        word = Simon.words.filter { $0 != word }.randomElement(using: &random) ?? "banana"
        isSimon = first || Int.random(in: 0..<10, using: &random) < 6
    }

    /// Returns true if this answered the round, right or wrong.
    mutating func hear<R: RandomNumberGenerator>(_ text: String, using random: inout R) -> Bool {
        guard ending == nil else { return false }
        let said = text.split(whereSeparator: { $0.isWhitespace }).map { CommandParser.clean(String($0)) }
        guard said.contains(word) || said.contains(word + "s") else { return false }
        if isSimon { score += 1; next(using: &random) } else { ending = "Simon didn't say!" }
        return true
    }

    mutating func timeUp<R: RandomNumberGenerator>(using random: inout R) {
        guard ending == nil else { return }
        if isSimon { ending = "Too slow! Simon said “\(word)”" } else { score += 1; next(using: &random) }
    }
}

// MARK: - Voice drawing

enum Ink: String, CaseIterable { case white, red, orange, yellow, green, blue, purple, pink, black }

struct Drawing {
    enum Kind: Equatable { case circle, square, triangle, star, heart, path([CGPoint]), stamp(String) }
    /// Positions are fractions of the screen; sizes are fractions of its height.
    struct Item: Equatable { var kind: Kind, at: CGPoint, size: CGFloat, ink: Ink }

    private(set) var items: [Item] = []
    private(set) var pen = CGPoint(x: 0.5, y: 0.5)
    private(set) var ink = Ink.white
    private(set) var size: CGFloat = 0.2

    private static let stamps = ["cat": "🐱", "dog": "🐶", "tree": "🌳", "house": "🏠", "sun": "☀️", "moon": "🌙", "flower": "🌸",
                                 "car": "🚗", "rocket": "🚀", "elephant": "🐘", "tiger": "🐯", "monkey": "🐵", "ghost": "👻",
                                 "fish": "🐟", "bird": "🐦", "pizza": "🍕", "cloud": "☁️", "robot": "🤖", "cow": "🐮"]
    private static let shapes: [String: Kind] = ["circle": Kind.circle, "square": Kind.square, "box": Kind.square, "triangle": Kind.triangle,
                                                 "star": Kind.star, "heart": Kind.heart]

    /// Carries out one spoken instruction. Returns false if it is not one.
    mutating func hear(_ text: String) -> Bool {
        let spoken: [String] = CommandParser.spokenForm(text).components(separatedBy: " ")
        var words: [String] = spoken.filter { !$0.isEmpty && $0 != "an" }
        guard let first = words.first else { return false }
        if ["undo", "oops"].contains(first) { if !items.isEmpty { items.removeLast() }; return true }
        if first == "clear" || words == ["start", "over"] { items = []; pen = CGPoint(x: 0.5, y: 0.5); return true }
        if words.contains("bigger") { resize(1.4); return true }
        if words.contains("smaller") { resize(1 / 1.4); return true }

        if ["go", "jump", "move"].contains(first), words.count > 1, let direction = Direction(rawValue: words[1]) {
            var step: CGFloat = 0.15
            if words.contains("little") || words.contains("bit") { step = 0.06 }
            if words.contains("lot") { step = 0.32 }
            go(direction, step, drawing: first == "go")
            return true
        }
        let color = words.compactMap { Ink(rawValue: $0) }.last
        if ["draw", "make", "add"].contains(first) { words.removeFirst() }
        for word in words {
            let kind = Drawing.shapes[word] ?? Drawing.stamps[word].map { Kind.stamp($0) }
            guard let kind else { continue }
            if let color { ink = color }
            items.append(Item(kind: kind, at: pen, size: size, ink: ink))
            return true
        }
        guard let color else { return false }
        ink = color
        if let last = items.indices.last { items[last].ink = color }
        return true
    }

    private mutating func resize(_ factor: CGFloat) {
        size = min(max(size * factor, 0.05), 0.8)
        if let last = items.indices.last { items[last].size = min(max(items[last].size * factor, 0.05), 0.8) }
    }

    private mutating func go(_ direction: Direction, _ step: CGFloat, drawing: Bool) {
        var to = pen
        switch direction {
        case .up: to.y -= step
        case .down: to.y += step
        case .left: to.x -= step * 0.62
        case .right: to.x += step * 0.62
        }
        to.x = min(max(to.x, 0.04), 0.96)
        to.y = min(max(to.y, 0.08), 0.92)
        if drawing {
            if let last = items.last, last.ink == ink, case .path(let points) = last.kind, points.last == pen {
                items[items.count - 1].kind = .path(points + [to])
            } else {
                items.append(Item(kind: .path([pen, to]), at: pen, size: size, ink: ink))
            }
        }
        pen = to
    }
}
