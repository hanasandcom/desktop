import XCTest
@testable import Hanasand

final class SidebarLayoutTests: XCTestCase {
    func testEachDragTracksTotalPointerMotionFromSavedWidth() {
        for layout in SidebarLayout.allCases {
            let start = layout.defaultWidth
            let offsets = [0.0, 1, 12, 23, 23, 15, 0, -11]
            XCTAssertEqual(offsets.map { layout.width(from: start, translation: $0) }, offsets.map { start + $0 })
            let saved = layout.width(from: start, translation: -11)
            XCTAssertEqual(layout.width(from: saved, translation: 5), start - 6)
        }
    }

    func testIndependentWidthsAndBounds() {
        XCTAssertNotEqual(SidebarLayout.main.storageKey, SidebarLayout.images.storageKey)
        XCTAssertEqual(SidebarLayout.main.width(from: 260, translation: -500), 210)
        XCTAssertEqual(SidebarLayout.main.width(from: 260, translation: 500), 380)
        XCTAssertEqual(SidebarLayout.images.width(from: 220, translation: -500), 170)
        XCTAssertEqual(SidebarLayout.images.width(from: 220, translation: 500), 320)
    }
}
