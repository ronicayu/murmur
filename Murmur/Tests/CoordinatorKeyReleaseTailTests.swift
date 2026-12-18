import XCTest
@testable import Murmur

// A key release keeps recording for a short tail before the audio engine
// stops; an auto-stop does not. No microphone, model or real pill is used:
// the engine's stop and the wait are replaced by recorders.

@MainActor
final class CoordinatorKeyReleaseTailTests: XCTestCase {

    private struct Stopped: Error {}

    /// A coordinator in `.recording` whose wait and engine stop append to `log`.
    /// The stop throws, so the flow ends without a transcription or a paste.
    private func makeRecordingCoordinator(
        log: Log, tail: Duration = .milliseconds(300)
    ) -> AppCoordinator {
        let coordinator = makeTestCoordinator()
        coordinator.keyReleaseTail = tail
        coordinator.sleepForTail = { [weak coordinator] duration in
            let isTranscribing = coordinator?.state == .transcribing
            log.append("sleep \(duration) transcribing=\(isTranscribing)")
        }
        coordinator.stopRecordingOverride = {
            log.append("stop")
            throw Stopped()
        }
        coordinator.forceStateForTesting(.recording)
        return coordinator
    }

    func test_defaultTail_is300ms() {
        XCTAssertEqual(AppCoordinator.defaultKeyReleaseTail, .milliseconds(300))
        XCTAssertEqual(makeTestCoordinator().keyReleaseTail, .milliseconds(300))
    }

    func test_keyRelease_waitsForTheTailBeforeTheEngineStops() async {
        let log = Log()
        let coordinator = makeRecordingCoordinator(log: log)

        await coordinator.handleHotkeyEventForTesting(.stopRecording)

        XCTAssertEqual(log.entries, ["sleep \(Duration.milliseconds(300)) transcribing=true", "stop"])
        coordinator.stop()
    }

    func test_autoStop_doesNotWait() async {
        let log = Log()
        let coordinator = makeRecordingCoordinator(log: log)

        await coordinator.stopAndTranscribeForTesting(trigger: .autoStop)

        XCTAssertEqual(log.entries, ["stop"])
        coordinator.stop()
    }

    func test_keyRelease_whenNotRecording_doesNotWaitOrStop() async {
        let log = Log()
        let coordinator = makeRecordingCoordinator(log: log)
        coordinator.forceStateForTesting(.idle)

        await coordinator.handleHotkeyEventForTesting(.stopRecording)

        XCTAssertEqual(log.entries, [])
        coordinator.stop()
    }

    func test_keyRelease_withTheRealWait_stillStopsWhenTheTaskIsCancelled() async {
        let log = Log()
        let coordinator = makeRecordingCoordinator(log: log, tail: .seconds(30))
        coordinator.sleepForTail = { try? await Task.sleep(for: $0) }

        let task = Task { @MainActor in
            await coordinator.handleHotkeyEventForTesting(.stopRecording)
        }
        task.cancel()
        await task.value

        XCTAssertEqual(log.entries, ["stop"])
        coordinator.stop()
    }
}

private final class Log: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func append(_ item: String) { lock.withLock { items.append(item) } }
    var entries: [String] { lock.withLock { items } }
}
