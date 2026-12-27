import AppKit
import AVFoundation

/// Speaks with the voices built into macOS. They are free, and work without the internet.
@MainActor
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
    /// True while talking. Hand must not listen then, or it would hear itself.
    var onTalking: (Bool) -> Void = { _ in }

    /// Created on first use: loading a voice takes memory.
    private var made: AVSpeechSynthesizer?
    private var synthesizer: AVSpeechSynthesizer {
        if let made { return made }
        let new = AVSpeechSynthesizer()
        new.delegate = self
        made = new
        return new
    }
    private let settings = UserDefaults.standard
    private var watch: Timer?
    private var usual: AVSpeechSynthesisVoice?
    /// When everything asked for should have been said, at a slow pace.
    private var deadline = Date()
    var isTalking: Bool { made?.isSpeaking ?? false }

    var isOn: Bool {
        get { !settings.bool(forKey: "voiceOff") }
        set { settings.set(!newValue, forKey: "voiceOff"); if !newValue { stop() } }
    }

    /// Identifier of the chosen voice.
    var chosen: String? {
        get { settings.string(forKey: "voice") }
        set { settings.set(newValue, forKey: "voice") }
    }

    struct Group { let title: String, voices: [AVSpeechSynthesisVoice] }

    /// Installed voices, best quality first.
    static func groups() -> [Group] {
        let all = AVSpeechSynthesisVoice.speechVoices()
        func inLanguage(_ code: String) -> [AVSpeechSynthesisVoice] {
            all.filter { $0.language == code && !isNovelty($0) }.sorted {
                $0.quality.rawValue != $1.quality.rawValue ? $0.quality.rawValue > $1.quality.rawValue : $0.name < $1.name
            }
        }
        let groups = [Group(title: "English (India)", voices: inLanguage("en-IN")), Group(title: "Hindi", voices: inLanguage("hi-IN")),
                      Group(title: "English (US)", voices: inLanguage("en-US")), Group(title: "English (UK)", voices: inLanguage("en-GB")),
                      Group(title: "Funny Voices", voices: all.filter(isNovelty).sorted { $0.name < $1.name })]
        return groups.filter { !$0.voices.isEmpty }
    }

    /// Used until the user chooses one: a natural Indian English voice, else a natural voice from
    /// another English, else the basic Indian one.
    private static func best() -> AVSpeechSynthesisVoice? {
        let english = groups().filter { $0.title.hasPrefix("English") }.flatMap(\.voices)
        return english.first { $0.quality != .default } ?? english.first
    }

    /// Zarvox, Bubbles and friends.
    private static func isNovelty(_ voice: AVSpeechSynthesisVoice) -> Bool {
        voice.identifier.hasPrefix("com.apple.speech.synthesis.voice.")
    }

    static func title(_ voice: AVSpeechSynthesisVoice) -> String {
        // The name often includes the quality already.
        if voice.name.contains("(") { return voice.name }
        switch voice.quality {
        case .premium: return voice.name + " (Premium)"
        case .enhanced: return voice.name + " (Enhanced)"
        default: return voice.name
        }
    }

    /// `always` speaks even when replies are turned off, for text the user asked to hear.
    func say(_ text: String, always: Bool = false) {
        guard isOn || always else { return }
        // Emoji would be read out as "thumbs up sign".
        let kept = text.unicodeScalars.filter { !($0.properties.isEmojiPresentation || $0.value == 0xFE0F || $0.value == 0x200D) }
        let plain = String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plain.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: plain)
        let picked = chosen.flatMap { AVSpeechSynthesisVoice(identifier: $0) }
        if picked == nil, usual == nil { usual = Voice.best() }
        utterance.voice = picked ?? usual
        // An English voice skips Hindi script, so switch for that.
        let isHindi = plain.unicodeScalars.contains { (0x0900...0x097F).contains($0.value) }
        if isHindi, utterance.voice?.language != "hi-IN", let hindi = Voice.groups().first(where: { $0.title == "Hindi" })?.voices.first {
            utterance.voice = hindi
        }
        onTalking(true)
        synthesizer.speak(utterance)
        deadline = max(deadline, Date()).addingTimeInterval(3 + Double(plain.count) / 6)
        checkAgain()
    }

    /// Some voices fail without reporting that they finished, or hang. Never stay deaf because of that.
    private func checkAgain() {
        watch?.invalidate()
        watch = after(1.5) { [weak self] in
            guard let self else { return }
            if self.synthesizer.isSpeaking, Date() < self.deadline { self.checkAgain(); return }
            self.stop()
            self.onTalking(false)
        }
    }

    /// Frees the loaded voice. The next thing said loads it again.
    func unload() {
        guard !isTalking else { return }
        watch?.invalidate()
        made = nil
        usual = nil // a better voice may have been downloaded meanwhile
    }

    func stop() {
        deadline = Date()
        if let made, made.isSpeaking { made.stopSpeaking(at: .immediate) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { finished() }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { finished() }

    nonisolated private func finished() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                // A short tail, so the last word fading from the speakers is not heard either.
                _ = after(0.15) { [weak self] in
                    guard let self, !self.synthesizer.isSpeaking else { return }
                    self.onTalking(false)
                }
            }
        }
    }
}
