import XCTest
@testable import Hanasand

final class LogEventWindowTests: XCTestCase {
  private struct Row: Identifiable, Equatable {
    var id: Int
    var updated = false
  }

  func testOlderPagesPreserveExistingRowsAndDeduplicateOverlaps() {
    let first = [Row(id: 5), Row(id: 4)]
    let page = [Row(id: 4), Row(id: 3), Row(id: 3), Row(id: 2)]
    let result = LogEventWindow.older(page, after: first, limit: 600)
    XCTAssertEqual(result.map(\.id), [5, 4, 3, 2])
    XCTAssertEqual(LogEventWindow.older([], after: result, limit: 600), result)
    XCTAssertEqual(LogEventWindow.older(page, after: result, limit: 600), result)
  }

  func testReadingPastLimitKeepsRequestedPageInOrder() {
    let events = (1...700).reversed().map { Row(id: $0) }
    let window = LogEventWindow.older(Array(events.suffix(100)), after: Array(events.prefix(600)), limit: 600)
    XCTAssertEqual(window, Array(events.suffix(600)))
  }

  func testLiveRefreshPrioritizesNewerValuesAndRetainsRecentRows() {
    let latest = [Row(id: 4), Row(id: 3, updated: true)]
    let current = [Row(id: 3), Row(id: 2), Row(id: 1)]
    XCTAssertEqual(LogEventWindow.latest(latest, before: current, limit: 3), latest + [Row(id: 2)])
  }
}
