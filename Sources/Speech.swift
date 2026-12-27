import AVFoundation
import Foundation
import Speech

/// Listens to the microphone and reports sentences. Uses Apple's speech recognition,
/// on this Mac when the chosen language supports it.
@MainActor
final class SpeechEngine {
    var onPartial: (String) -> Void = { _ in }
    var onSentence: (String) -> Void = { _ in }
    var onProblem: (String) -> Void = { _ in }
    /// Seconds of silence to wait for, given what has been heard so far.
    var settleDelay: (String) -> Double = { _ in 0.8 }
    var hints: [String] = []
    var dictating = false
    /// True while only listening for the wake word. That always happens on this Mac.
    private(set) var isWaiting = false

    private(set) var isRunning = false
    private(set) var onDevice = false

    private let audio = AVAudioEngine()
    private let feed = AudioFeed()
    private var recognizer: SFSpeechRecognizer?
    private var wakeRecognizer: SFSpeechRecognizer?
    private var wakeOptions: [String] = []
    private var task: SFSpeechRecognitionTask?
    private var session = 0
    private var heard = ""
    private var settleTimer: Timer?
    private var rotateTimer: Timer?
    private var failures = 0
    private var observer: NSObjectProtocol?
    private var startedSession = Date.distantPast
    private var lastSpeech: Date?
    private var problem: String?
    private var restarts = 0
    private var started = 0
    private var events: [String] = []

    // MARK: What is going on

    /// One line for the menu.
    var status: String {
        if !isRunning { return problem ?? "The microphone is off" }
        if feed.isDeaf { return "Talking, not listening" }
        if feed.secondsSinceAudio > 3 { return "No sound is coming from the microphone" }
        if feed.isSilent { return "The microphone is silent. Check its permission and input" }
        if let problem { return problem }
        return isWaiting ? "Waiting for “hi hand”" : "Listening for commands"
    }

    /// For a problem report. Never contains what was said.
    var report: String {
        let ago = lastSpeech.map { "\(Int(Date().timeIntervalSince($0))) s ago" } ?? "never"
        return """
        Status: \(status)
        Input: \(audio.inputNode.outputFormat(forBus: 0).sampleRate) Hz, last audio \(String(format: "%.1f", feed.secondsSinceAudio)) s ago, silent \(feed.isSilent)
        Language: \(recognizer?.locale.identifier ?? "none"), on device \(onDevice), wake word \(wakeRecognizer?.locale.identifier ?? "not possible")
        Loudness: \(feed.loudness)
        Recognition started \(started) times, last speech recognized: \(ago)
        Events:
        \(events.joined(separator: "\n"))
        """
    }

    private func note(_ event: String) {
        let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        events.append(time + " " + event)
        if events.count > 40 { events.removeFirst() }
    }

    private func fail(_ text: String) {
        problem = text
        note(text)
        onProblem(text)
    }

    /// False if this Mac cannot recognize speech by itself, so background listening is not possible.
    var canWait: Bool { wakeRecognizer != nil }

    /// Ignores the microphone while Hand is talking, so it never obeys itself.
    func setDeaf(_ deaf: Bool) {
        guard feed.isDeaf != deaf else { return }
        feed.isDeaf = deaf
        note(deaf ? "talking" : "done talking")
        if !deaf { beginSession() }
    }

    /// The next language that can be recognized on this Mac.
    private func nextWakeRecognizer() -> SFSpeechRecognizer? {
        while !wakeOptions.isEmpty {
            let id = wakeOptions.removeFirst()
            wakeOptions.removeAll { $0 == id }
            if let found = SFSpeechRecognizer(locale: Locale(identifier: id)), found.supportsOnDeviceRecognition { return found }
        }
        return nil
    }

    /// Switches between listening for the wake word and listening for commands.
    func setWaiting(_ waiting: Bool) {
        guard isRunning, waiting != isWaiting else { return }
        isWaiting = waiting
        note(waiting ? "waiting for the wake word" : "awake")
        beginSession()
    }

    func start(locale: String) {
        stop()
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)) else {
            fail("Speech recognition does not support \(locale)")
            return
        }
        self.recognizer = recognizer
        onDevice = recognizer.supportsOnDeviceRecognition
        // Background listening must never leave the Mac. If the chosen language cannot run here, another English can hear "hi hand".
        problem = nil
        feed.isDeaf = false
        restarts = 0
        wakeOptions = [locale, "en-US", "en-GB", "en-IN"]
        wakeRecognizer = nextWakeRecognizer()
        isWaiting = canWait
        guard startAudio() else { return }
        isRunning = true
        failures = 0
        feed.onVoice = { [weak self] in DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.voiceChanged() } } }
        note("started, " + (isWaiting ? "waiting for the wake word" : "listening for commands"))
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: audio, queue: .main) { [weak self] _ in
            // Headphones plugged in or out: the microphone format may have changed.
            MainActor.assumeIsolated { self?.restartAudio() }
        }
        beginSession()
    }

    func stop() {
        isRunning = false
        session += 1
        settleTimer?.invalidate()
        rotateTimer?.invalidate()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        feed.replace(with: nil)
        task?.cancel()
        task = nil
        audio.inputNode.removeTap(onBus: 0)
        audio.stop()
        heard = ""
    }

    private func startAudio() -> Bool {
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            fail("No microphone found")
            return false
        }
        input.removeTap(onBus: 0)
        SpeechEngine.installTap(on: input, format: format, feed: feed)
        feed.startClock()
        audio.prepare()
        do {
            try audio.start()
            return true
        } catch {
            input.removeTap(onBus: 0)
            fail("Microphone error: \(error.localizedDescription)")
            return false
        }
    }

    /// The tap runs on an audio thread, so its closure must not belong to the main actor.
    nonisolated private static func installTap(on input: AVAudioInputNode, format: AVAudioFormat, feed: AudioFeed) {
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            feed.append(buffer)
        }
    }

    private func restartAudio() {
        guard isRunning else { return }
        audio.stop()
        note("the audio device changed")
        if startAudio() { restarts = 0; problem = nil; beginSession(); return }
        // A device that is still switching can fail for a moment, so try a few times before giving up.
        restarts += 1
        if restarts > 5 {
            stop()
            fail("The microphone stopped working. Turn it off and on again")
        } else {
            after(1) { [weak self] in self?.restartAudio() }
        }
    }

    /// Runs recognition only while someone may be talking, when waiting for the wake word.
    private func voiceChanged() {
        guard isRunning, isWaiting else { return }
        if feed.hasVoice {
            if task == nil { beginSession() }
        } else if heard.isEmpty {
            rest()
        } // Otherwise the sentence finishes first, and then beginSession() rests.
    }

    /// Stops recognition. The microphone stays on, watching only for loudness.
    private func rest() {
        session += 1
        heard = ""
        settleTimer?.invalidate()
        rotateTimer?.invalidate()
        feed.replace(with: nil)
        task?.cancel()
        task = nil
    }

    /// Starts a fresh recognition request. The microphone keeps running, so no words are lost in between.
    private func beginSession() {
        guard isRunning, let recognizer = isWaiting ? wakeRecognizer : recognizer else { return }
        if isWaiting, !feed.hasVoice { rest(); return }
        started += 1
        session += 1
        startedSession = Date()
        let current = session
        heard = ""
        settleTimer?.invalidate()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = isWaiting || onDevice
        request.taskHint = dictating ? .dictation : .search
        request.addsPunctuation = dictating
        request.contextualStrings = dictating ? [] : Array((["hi hand", "hey hand", "hand"] + hints).prefix(100))
        feed.replace(with: request)
        task?.cancel()
        task = SpeechEngine.recognize(recognizer, request) { [weak self] text, isFinal, error in
            self?.received(text, isFinal: isFinal, error: error, from: current)
        }

        // Apple limits the length of one request, so renew it while nobody is talking.
        rotateTimer?.invalidate()
        rotateTimer = after(45) { [weak self] in
            guard let self, self.session == current else { return }
            if self.heard.isEmpty { self.beginSession() } else { self.finishSentence() }
        }
    }

    nonisolated private static func recognize(
        _ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest,
        _ handler: @escaping @MainActor (String?, Bool, NSError?) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let problem = error as NSError?
            DispatchQueue.main.async { MainActor.assumeIsolated { handler(text, isFinal, problem) } }
        }
    }

    private func received(_ text: String?, isFinal: Bool, error: NSError?, from source: Int) {
        guard isRunning, source == session else { return }
        if let text, !text.isEmpty, text != heard {
            failures = 0
            problem = nil
            lastSpeech = Date()
            heard = text
            onPartial(text)
            settleTimer?.invalidate()
            settleTimer = after(settleDelay(text)) { [weak self] in
                guard let self, self.session == source else { return }
                self.finishSentence()
            }
        }
        if isFinal || error != nil {
            if !heard.isEmpty { finishSentence(); return }
            if let error { recover(from: error); return }
            // Never restart in a tight loop.
            if Date().timeIntervalSince(startedSession) < 0.3 { pause(0.5) } else { beginSession() }
        }
    }

    private func finishSentence() {
        let sentence = heard
        beginSession()
        if !sentence.isEmpty { onSentence(sentence) }
    }

    private func recover(from error: NSError) {
        // 1110 is "no speech detected": normal while the room is quiet.
        let isQuiet = error.code == 1110
        if isQuiet, Date().timeIntervalSince(startedSession) > 0.3 { beginSession(); return }
        failures += 1
        if !isQuiet { note("\(error.domain) \(error.code): \(error.localizedDescription)") }
        if error.domain == "kLSRErrorDomain" && error.code == 201 {
            fail("Turn on Dictation in System Settings > Keyboard")
        } else if failures == 3, isWaiting, let other = nextWakeRecognizer() {
            // The language may be listed as available without being downloaded. Try another one.
            wakeRecognizer = other
            failures = 0
            note("wake word: switching to \(other.locale.identifier)")
        } else if failures == 3 {
            fail("Speech: \(error.localizedDescription)")
        }
        pause(min(Double(failures + 1) * 0.5, 5))
    }

    private func pause(_ seconds: Double) {
        session += 1
        let waiting = session
        after(seconds) { [weak self] in
            guard let self, self.session == waiting else { return }
            self.beginSession()
        }
    }
}

/// Hands audio from the audio thread to whichever request is current.
/// While waiting for the wake word it keeps only the last second, until someone starts talking.
final class AudioFeed: @unchecked Sendable {
    /// Called on the audio thread when talking starts or stops.
    var onVoice: @Sendable () -> Void = {}

    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var deaf = false
    private var lastAudio = Date()
    private var lastSound = Date()
    private var gate = VoiceGate()
    private var level = 0.0
    private var recent: [AVAudioPCMBuffer] = []
    private var recentSeconds = 0.0

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    var isDeaf: Bool {
        get { locked { deaf } }
        set { locked { deaf = newValue; if newValue { recent = []; recentSeconds = 0 } } }
    }
    var hasVoice: Bool { locked { gate.isOpen } }
    var secondsSinceAudio: Double { locked { Date().timeIntervalSince(lastAudio) } }
    var isSilent: Bool { locked { Date().timeIntervalSince(lastSound) > 5 } }
    var loudness: String { locked { String(format: "now %.4f, room %.4f, voice %@", level, gate.floor, gate.isOpen ? "yes" : "no") } }

    func startClock() { locked { lastAudio = Date(); lastSound = Date() } }

    func append(_ buffer: AVAudioPCMBuffer) {
        // Every fourth sample is plenty to judge loudness.
        var sum: Float = 0, count = 0
        if let samples = buffer.floatChannelData?[0] {
            for i in stride(from: 0, to: Int(buffer.frameLength), by: 4) { sum += samples[i] * samples[i]; count += 1 }
        }
        let loud = count > 0 ? Double((sum / Float(count)).squareRoot()) : 0
        let seconds = buffer.format.sampleRate > 0 ? Double(buffer.frameLength) / buffer.format.sampleRate : 0

        lock.lock()
        let now = Date()
        lastAudio = now
        // A blocked microphone still delivers audio, but every sample is exactly zero.
        if loud > 0 { lastSound = now }
        level = loud
        var changed = false
        if !deaf {
            changed = gate.hear(loud, seconds: seconds)
            if let request {
                request.append(buffer)
            } else if let copy = AudioFeed.copy(buffer) {
                recent.append(copy)
                recentSeconds += seconds
                // Enough to keep the start of "hi hand" while recognition starts up.
                while recentSeconds > (gate.isOpen ? 4 : 1), recent.count > 1 {
                    let old = recent.removeFirst()
                    recentSeconds -= Double(old.frameLength) / old.format.sampleRate
                }
            }
        }
        lock.unlock()
        if changed { onVoice() }
    }

    /// Switches to another request, or to none. A new one first gets the audio that was kept.
    func replace(with new: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        let old = request
        request = new
        if let new {
            for buffer in recent { new.append(buffer) }
            recent = []
            recentSeconds = 0
        }
        lock.unlock()
        old?.endAudio()
    }

    /// The audio system may reuse its buffers, so keep a copy.
    private static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let from = buffer.floatChannelData,
              let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength),
              let to = copy.floatChannelData else { return nil }
        copy.frameLength = buffer.frameLength
        let isInterleaved = buffer.format.isInterleaved
        let channels = Int(buffer.format.channelCount), frames = Int(buffer.frameLength)
        for channel in 0..<(isInterleaved ? 1 : channels) {
            to[channel].update(from: from[channel], count: isInterleaved ? frames * channels : frames)
        }
        return copy
    }
}

/// Runs something on the main thread after a delay. Invalidate the timer to cancel.
@MainActor @discardableResult
func after(_ seconds: Double, _ body: @escaping @MainActor () -> Void) -> Timer {
    let timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated { body() } }
    // Lets macOS group long timers with other work, so the processor can sleep longer.
    if seconds >= 2 { timer.tolerance = seconds * 0.1 }
    return timer
}
