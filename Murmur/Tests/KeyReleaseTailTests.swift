import XCTest
@testable import Murmur

final class KeyReleaseTailTests: XCTestCase {

    /// Runs the tail against `speech(elapsed)` polled every `pollInterval`;
    /// returns when it stops.
    private func stopTime(speech: (Duration) -> Bool?) -> Duration {
        var tail = KeyReleaseTail()
        var elapsed: Duration = .zero
        while tail.step(elapsed: elapsed, isSpeech: speech(elapsed)) == .keepRecording {
            elapsed += KeyReleaseTail.pollInterval
            if elapsed > .seconds(10) { XCTFail("never stopped"); break }
        }
        return elapsed
    }

    func test_constants() {
        XCTAssertEqual(KeyReleaseTail.minimum, .milliseconds(100))
        XCTAssertEqual(KeyReleaseTail.maximum, .milliseconds(600))
        XCTAssertEqual(KeyReleaseTail.fallback, .milliseconds(300))
    }

    func test_speechAlreadyEnded_stopsAtTheMinimum() {
        XCTAssertEqual(stopTime { _ in false }, .milliseconds(100))
    }

    func test_keepsRecordingWhileSpeech() {
        var tail = KeyReleaseTail()
        for ms in stride(from: 0, to: 600, by: 25) {
            XCTAssertEqual(tail.step(elapsed: .milliseconds(ms), isSpeech: true), .keepRecording)
        }
    }

    func test_speechEndingMidTail_stopsOnTheSecondQuietReading() {
        let stop = stopTime { $0 < .milliseconds(400) }
        XCTAssertEqual(stop, .milliseconds(425))
    }

    func test_oneStrayQuietReadingDoesNotStop() {
        let stop = stopTime { $0 == .milliseconds(300) ? false : ($0 < .milliseconds(500)) }
        XCTAssertEqual(stop, .milliseconds(525))
    }

    func test_speechThatNeverEnds_stopsAtTheMaximum() {
        XCTAssertEqual(stopTime { _ in true }, .milliseconds(600))
    }

    func test_noVad_isAFixed300ms() {
        XCTAssertEqual(stopTime { _ in nil }, .milliseconds(300))
    }
}
