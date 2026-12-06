import XCTest
@testable import WoWSiliconSwift

final class AniWowTransferMeterTests: XCTestCase {
    func testResumedBytesCountTowardProgressButNotSpeed() throws {
        var meter = AniWowTransferMeter(initialBytes: 400_000_000, totalBytes: 1_000_000_000, now: 10)
        let sample = meter.sample(receivedBytes: 420_000_000, now: 12)
        XCTAssertEqual(sample.fraction, 0.42, accuracy: 0.0001)
        XCTAssertEqual(sample.bytesPerSecond, 10_000_000, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(sample.remainingSeconds), 58, accuracy: 0.01)
        XCTAssertTrue(sample.summary.contains("MB/s"))
        XCTAssertTrue(sample.summary.contains("58s remaining"))
    }

    func testStartupAndUnknownLengthDoNotInventAnETA() {
        var meter = AniWowTransferMeter(initialBytes: 0, totalBytes: 1_000_000, now: 10)
        let waiting = meter.sample(receivedBytes: 0, now: 11)
        XCTAssertNil(waiting.remainingSeconds)
        XCTAssertTrue(waiting.summary.contains("Calculating time remaining"))
        XCTAssertNil(AniWowTransferSample(receivedBytes: 100, totalBytes: 0, bytesPerSecond: 100).remainingSeconds)
    }

    func testSpeedIsSmoothedAndCompletionNeverGoesPastOneHundredPercent() {
        var meter = AniWowTransferMeter(initialBytes: 0, totalBytes: 1000, now: 0)
        _ = meter.sample(receivedBytes: 100, now: 1)
        let next = meter.sample(receivedBytes: 300, now: 2)
        XCTAssertEqual(next.bytesPerSecond, 125, accuracy: 0.01)
        let complete = meter.sample(receivedBytes: 1100, now: 3)
        XCTAssertEqual(complete.fraction, 1)
        XCTAssertEqual(complete.remainingSeconds, 0)
    }
}
