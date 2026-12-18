import Foundation

/// Decides how long recording continues after a hotkey release. Pure, so the
/// rule is tested with scripted readings instead of a microphone or real time.
///
/// With a VAD: keep recording while it reports speech, but at least `minimum`
/// (audio still in the tap pipeline, utterances too short to open a segment)
/// and at most `maximum`. Silero's speech flag turns off about 330 ms after
/// the last sound (its 250 ms min-silence window plus one frame), which is the
/// padding after the speech; no extra window is added here.
/// Without a VAD: a fixed `fallback`.
struct KeyReleaseTail {
    static let minimum: Duration = .milliseconds(100)
    /// Background talk (people, TV) reads as speech to Silero and would run the
    /// tail to the cap, appending other people's words; the measured need is ~250 ms.
    static let maximum: Duration = .milliseconds(600)
    static let fallback: Duration = .milliseconds(300)
    static let pollInterval: Duration = .milliseconds(25)

    /// Consecutive "not speech" readings required to stop, so one stray
    /// reading cannot end the tail.
    static let requiredQuietReadings = 2

    private var quietReadings = 0

    enum Tick: Equatable {
        case keepRecording
        case stop
    }

    /// - Parameters:
    ///   - elapsed: time since the key release.
    ///   - isSpeech: the VAD's reading, or nil when no VAD is active.
    mutating func step(elapsed: Duration, isSpeech: Bool?) -> Tick {
        guard let isSpeech else { return elapsed >= Self.fallback ? .stop : .keepRecording }
        if elapsed >= Self.maximum { return .stop }
        quietReadings = isSpeech ? 0 : quietReadings + 1
        if elapsed >= Self.minimum && quietReadings >= Self.requiredQuietReadings { return .stop }
        return .keepRecording
    }
}
