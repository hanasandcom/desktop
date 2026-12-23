import SwiftUI
import XCTest
@testable import Hanasand

final class GalleryThumbnailTests: XCTestCase {
    func testTrashPreviewUsesOwnerOnlyVariant() async throws {
        var settings = HanasandDesktopSettings()
        settings.userID = "owner"
        settings.authToken = "fixture"
        settings.cdnBaseURL = "https://cdn.hanasand.test/api"
        let client = try GalleryAlbumClient(settings: settings) { request in
            XCTAssertEqual(request.url?.query, "variant=thumbnail&trash=1")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
            let response = HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: 200,
                httpVersion: nil, headerFields: ["Content-Type":"image/webp"])!
            return (Data([1]), response)
        }
        _ = try await client.thumbnail(for: "file", trash: true)
    }

    @MainActor func testBottomAnchoredGridRendersPhotosOnFirstAppearance() async throws {
        guard ProcessInfo.processInfo.environment["DESKTOP_LANGUAGE_CAPTURE"] != nil else { throw XCTSkip() }
        _ = NSApplication.shared
        func sample(_ color: NSColor) throws -> Data {
            let picture = NSImage(size: NSSize(width: 36, height: 18), flipped: false) { rect in
                color.setFill()
                rect.fill()
                return true
            }
            return try XCTUnwrap(picture.tiffRepresentation)
        }
        let red = try sample(.red)
        let blue = try sample(.blue)
        let older = try sample(.green)
        let prefix = UUID().uuidString
        let grid = ScrollView {
            LazyVStack {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                    ForEach(0..<60, id: \.self) { index in
                        let file = GalleryLibraryItem(id: prefix + String(index), name: nil, type: "image/jpeg", isFavorite: false)
                        GalleryLibraryThumbnail(settings: HanasandDesktopSettings(), file: file,
                            sessionRevision: 0, trash: false, fetch: { _, _, _ in
                                index < 50 ? older : (index.isMultiple(of: 2) ? red : blue)
                            }).frame(height: 184)
                    }
                }
            }
        }.defaultScrollAnchor(.bottom).frame(width: 1020, height: 380)
        let host = NSHostingView(rootView: grid)
        let window = NSWindow(contentRect: CGRect(x: -5000, y: -5000, width: 1020, height: 380),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(650))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        for column in 0..<5 {
            for row in 0..<2 {
                let pixel = bitmap.colorAt(x: bitmap.pixelsWide * (2 * column + 1) / 10,
                                           y: bitmap.pixelsHigh * (2 * row + 1) / 4)
                let color = try XCTUnwrap(pixel?.usingColorSpace(.sRGB))
                // Check channel dominance because the display profile transforms exact RGB values.
                let isRed = (5 * row + column).isMultiple(of: 2)
                let primary = isRed ? color.redComponent : color.blueComponent
                XCTAssertGreaterThan(primary, color.greenComponent + 0.45)
                XCTAssertGreaterThan(primary, (isRed ? color.blueComponent : color.redComponent) + 0.45)
            }
        }
    }
}
