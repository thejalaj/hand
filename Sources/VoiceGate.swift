import Foundation

/// Decides from loudness alone whether somebody may be talking. It costs almost nothing,
/// so speech recognition, which is expensive, only has to run while this is open.
struct VoiceGate {
    private(set) var isOpen = false
    /// What the room sounds like when nobody talks.
    private(set) var floor: Double = 0.002
    private var quietFor = 0.0

    static let faintest = 0.0012
    /// Pauses inside a sentence must not close it.
    static let patience = 2.0

    /// `level` is the average loudness of a piece of audio, from 0 to 1, and `seconds` its length.
    /// Returns true if the gate opened or closed.
    mutating func hear(_ level: Double, seconds: Double) -> Bool {
        let isVoice = level > max(floor * 2.2, VoiceGate.faintest)
        // Follow a quieter room at once and a louder one slowly, so talking does not count as the new silence
        // but a fan that keeps running does.
        let speed = level < floor ? 0.4 : 12.0
        floor += (level - floor) * min(1, seconds / speed)
        floor = max(floor, 0.0001)

        if isVoice {
            quietFor = 0
            if !isOpen { isOpen = true; return true }
        } else if isOpen {
            quietFor += seconds
            if quietFor >= VoiceGate.patience { isOpen = false; return true }
        }
        return false
    }
}
