import XCTest
@testable import Murmur

// A key release keeps recording for a VAD-decided tail before the audio
// engine stops; an auto-stop does not. No microphone, model or real pill is
// used: the clock, the wait, the speech reading and the engine's stop are fakes.

@MainActor
final class CoordinatorKeyReleaseTailTests: XCTestCase {

    private struct Stopped: Error {}

    /// A coordinator in `.recording` with a fake clock that `sleepForTail`
    /// advances, `speech(elapsed)` as the VAD reading, and an engine stop that
    /// logs the elapsed time. The stop throws, so the flow ends without a
    /// transcription or a paste.
    private func makeRecordingCoordinator(
        log: Log, speech: @escaping @Sendable (Duration) -> Bool?
    ) -> AppCoordinator {
        let coordinator = makeTestCoordinator()
        let clock = FakeClock()
        coordinator.tailClock = { clock.now }
        coordinator.tailSpeechReading = { speech(clock.now) }
        coordinator.sleepForTail = { duration in clock.advance(duration) }
        coordinator.stopRecordingOverride = {
            log.append("stop at \(clock.now)")
            throw Stopped()
        }
        coordinator.forceStateForTesting(.recording)
        return coordinator
    }

    func test_keyRelease_withoutVad_recordsTheFixed300ms() async {
        let log = Log()
        let coordinator = makeRecordingCoordinator(log: log) { _ in nil }

        await coordinator.handleHotkeyEventForTesting(.stopRecording)

        XCTAssertEqual(log.entries, ["stop at \(Duration.milliseconds(300))"])
        coordinator.stop()
    }

    func test_keyRelease_speechAlreadyEnded_stopsAtTheMinimum() async {
        let log = Log()
        let coordinator = makeRecordingCoordinator(log: log) { _ in false }

        await coordinator.handleHotkeyEventForTesting(.stopRecording)

        XCTAssertEqual(log.entries, ["stop at \(Duration.milliseconds(100))"])
        coordinator.stop()
    }

    func test_keyRelease_keepsRecordingWhileSpeech_thenStopsWhenItEnds() async {
        let log = Log()
        let coordinator = makeRecordingCoordinator(log: log) { $0 < .milliseconds(400) }

        await coordinator.handleHotkeyEventForTesting(.stopRecording)

        XCTAssertEqual(log.entries, ["stop at \(Duration.milliseconds(425))"])
        coordinator.stop()
    }

    func test_keyRelease_speechThatNeverEnds_stopsAtTheMaximum() async {
        let log = Log()
        let coordinator = makeRecordingCoordinator(log: log) { _ in true }

        await coordinator.handleHotkeyEventForTesting(.stopRecording)

        XCTAssertEqual(log.entries, ["stop at \(Duration.milliseconds(600))"])
        coordinator.stop()
    }

    func test_keyRelease_withNoVadAttached_audioReportsNoReading() {
        XCTAssertNil(makeTestCoordinator().audio.isSpeechOngoing)
    }

    func test_autoStop_doesNotWait() async {
        let log = Log()
        let coordinator = makeRecordingCoordinator(log: log) { _ in true }

        await coordinator.stopAndTranscribeForTesting(trigger: .autoStop)

        XCTAssertEqual(log.entries, ["stop at \(Duration.zero)"])
        coordinator.stop()
    }

    func test_keyRelease_whenNotRecording_doesNotWaitOrStop() async {
        let log = Log()
        let coordinator = makeRecordingCoordinator(log: log) { _ in true }
        coordinator.forceStateForTesting(.idle)

        await coordinator.handleHotkeyEventForTesting(.stopRecording)

        XCTAssertEqual(log.entries, [])
        coordinator.stop()
    }

    func test_keyRelease_withTheRealWait_stillStopsWhenTheTaskIsCancelled() async {
        let log = Log()
        let coordinator = makeRecordingCoordinator(log: log) { _ in true }
        coordinator.sleepForTail = { try? await Task.sleep(for: $0) }
        coordinator.tailClock = { .zero }

        let task = Task { @MainActor in
            await coordinator.handleHotkeyEventForTesting(.stopRecording)
        }
        task.cancel()
        await task.value

        XCTAssertEqual(log.entries, ["stop at \(Duration.zero)"])
        coordinator.stop()
    }
}

private final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Duration = .zero
    var now: Duration { lock.withLock { current } }
    func advance(_ d: Duration) { lock.withLock { current += d } }
}

private final class Log: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func append(_ item: String) { lock.withLock { items.append(item) } }
    var entries: [String] { lock.withLock { items } }
}
