import XCTest
@testable import Hanasand

final class AIWorkingProgressTests: XCTestCase {
    @MainActor func testCompactDurations() {
        let start = Date(timeIntervalSince1970: 0)
        for (seconds, expected) in [(5, "5s"), (61, "1m 1s"), (3600, "1h 0m 0s"), (54150, "15h 2m 30s")] {
            let end = start.addingTimeInterval(Double(seconds))
            XCTAssertEqual(AIWorkingProgressView.elapsedText(since: start, at: end), expected)
        }
    }
}
