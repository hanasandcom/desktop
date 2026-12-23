import SwiftUI
import XCTest
@testable import Hanasand

final class GallerySearchFocusTests: XCTestCase {
    @MainActor func testOutsideClicksKeepQueryAndReachDestination() async throws {
        guard ProcessInfo.processInfo.environment["DESKTOP_LANGUAGE_CAPTURE"] != nil else { throw XCTSkip() }
        _ = NSApplication.shared
        var query = "December"
        var clicks = 0
        let content = HStack(spacing: 0) {
            GallerySearchField(search: Binding(get: { query }, set: { query = $0 })).frame(width: 240)
            Color.clear.frame(width: 100)
            Button("Refresh") { clicks += 1 }.frame(width: 100)
        }.frame(width: 440, height: 80)
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 440, height: 80),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: content)
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(200))

        func click(_ x: CGFloat) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 40),
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
                NSApp.sendEvent(event)
                try await Task.sleep(for: .milliseconds(40))
            }
            try await Task.sleep(for: .milliseconds(100))
        }

        try await click(40)
        XCTAssertTrue(window.firstResponder is NSTextView)
        try await click(80)
        XCTAssertTrue(window.firstResponder is NSTextView)
        try await click(280)
        XCTAssertFalse(window.firstResponder is NSTextView)
        try await click(40)
        XCTAssertTrue(window.firstResponder is NSTextView)
        try await click(390)
        XCTAssertFalse(window.firstResponder is NSTextView)
        XCTAssertEqual(clicks, 1)
        XCTAssertEqual(query, "December")
    }
}
