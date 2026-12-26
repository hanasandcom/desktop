#if DEBUG
import AppKit
import SwiftUI
import XCTest
@testable import Hanasand

final class DesktopPreviewIdentityTests: XCTestCase {
    @MainActor func testPreviewIdentityTracksResourceAndAccessChanges() async {
        let model = DesktopAgentModel(visualFixture: ())
        model.settings.userID = "synthetic"
        model.settings.authToken = "synthetic-session"
        model.selectedDashboardPath = "/cdn/files"
        model.selectedNativeDashboardDetailID = "sample"
        let initial = model.desktopPreviewIdentity
        model.selectedDashboardTitle = "File preview"
        XCTAssertEqual(initial, model.desktopPreviewIdentity)
        model.selectedNativeDashboardDetailID = "different"
        XCTAssertNotEqual(initial, model.desktopPreviewIdentity)
        model.selectedNativeDashboardDetailID = "sample"
        model.settings.authToken = "another-session"
        let otherSession = model.desktopPreviewIdentity
        XCTAssertNotEqual(initial, otherSession)
        model.settings.impersonatingUserID = "another-account"
        let otherAccount = model.desktopPreviewIdentity
        XCTAssertNotEqual(otherSession, otherAccount)
        model.settings.cdnBaseURL = "https://another.invalid/api"
        XCTAssertNotEqual(otherAccount, model.desktopPreviewIdentity)
        model.selectedDashboardPath = "/sandbox/result"
        model.selectedNativeDashboardQuery = ["token": "example", "run": "a"]
        let firstRun = model.desktopPreviewIdentity
        model.selectedNativeDashboardQuery["run"] = "b"
        XCTAssertNotEqual(firstRun, model.desktopPreviewIdentity)
        model.selectedNativeDashboardQuery = ["token": "replacement", "run": "a"]
        XCTAssertNotEqual(firstRun, model.desktopPreviewIdentity)
    }

    @MainActor func testSharedAlbumFollowsSelectedLanguageAndUsesAppliedFilters() async {
        let model = DesktopAgentModel(visualFixture: ())
        for (language, search, months, empty, filtered) in [
            (DesktopLanguage.norwegian, "Søk i bilder", "Alle måneder", "Ingen delte bilder", "Ingen medier samsvarer med filtrene."),
            (.english, "Search photos", "All months", "No shared photos", "No media matches these filters."),
            (.spanish, "Buscar fotos", "Todos los meses", "Sin fotos compartidas", "Ningún archivo coincide con los filtros.")
        ] {
            model.selectLanguage(language)
            let labels = SharedAlbumLabels(locale: model.selectedLanguage.locale)
            XCTAssertEqual(labels.search, search)
            XCTAssertEqual(labels.allMonths, months)
            XCTAssertEqual(labels.empty(search: "  ", month: ""), empty)
            XCTAssertEqual(labels.empty(search: "fjord", month: ""), filtered)
            XCTAssertEqual(labels.empty(search: "", month: "2026-10"), filtered)
        }
    }

    @MainActor func testRenderSyntheticSharedAlbum() async throws {
        guard let directory = ProcessInfo.processInfo.environment["DESKTOP_REVIEW"] else { throw XCTSkip() }
        _ = NSApplication.shared
        for language in DesktopLanguage.allCases {
            for width in [860, 1340] {
                try await renderSharedAlbum(width: width, language: language, directory: directory)
            }
        }
    }

    @MainActor private func renderSharedAlbum(width: Int, language: DesktopLanguage, directory: String) async throws {
        let model = DesktopAgentModel(visualFixture: ())
        model.selectLanguage(language)
        let theme = DesktopTheme(preference: .light, systemScheme: .light)
        let root = NativePublicAlbumPanel(token: "synthetic-album")
            .environmentObject(model)
            .environment(\.desktopTheme, theme)
            .environment(\.locale, model.selectedLanguage.locale)
            .preferredColorScheme(.light)
            .padding(24)
            .frame(width: CGFloat(width), height: 880, alignment: .topLeading)
            .background(theme.background)
        let host = NSHostingView(rootView: root)
        let rect = CGRect(x: 0, y: 0, width: CGFloat(width), height: 880)
        host.frame = rect
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.displayIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let prefix = language == .norwegian ? "shared-album" : "shared-album-\(language.rawValue)"
        let url = URL(fileURLWithPath: directory).appendingPathComponent("\(prefix)-\(width).png")
        try data.write(to: url, options: .atomic)
        window.contentView = nil
    }
}
#endif
