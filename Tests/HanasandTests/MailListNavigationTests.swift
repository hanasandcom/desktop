import XCTest
@testable import Hanasand

final class MailListNavigationTests: XCTestCase {
    func testArrowSelectionUsesOnlyVisibleRows() {
        let visible = ["first", "last"]
        XCTAssertEqual(MailListNavigation.target(in: visible, current: nil, offset: 1), "first")
        XCTAssertEqual(MailListNavigation.target(in: visible, current: "first", offset: 1), "last")
        XCTAssertEqual(MailListNavigation.target(in: visible, current: "last", offset: 1), "last")
        XCTAssertEqual(MailListNavigation.target(in: visible, current: "last", offset: -1), "first")
        XCTAssertEqual(MailListNavigation.target(in: visible, current: "first", offset: -1), "first")
    }

    func testEmptyAndFilteredOutSelection() {
        XCTAssertNil(MailListNavigation.target(in: [], current: "removed", offset: 1))
        XCTAssertEqual(MailListNavigation.target(in: ["first", "last"], current: "removed", offset: -1), "last")
        XCTAssertEqual(MailListNavigation.target(in: ["first", "last"], current: "removed", offset: 1), "first")
    }
}
