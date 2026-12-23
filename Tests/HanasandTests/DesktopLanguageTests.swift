import SwiftUI
import XCTest
@testable import Hanasand

final class DesktopLanguageTests: XCTestCase {
    @MainActor func testSwitchAndRestore() throws {
        let model = DesktopAgentModel(visualFixture: ())
        for (language, settings, mail, cancel) in [
            (DesktopLanguage.spanish, "Configuración", "Correo", "Cancelar"),
            (.norwegian, "Innstillinger", "E-post", "Avbryt"),
            (.english, "Settings", "Mail", "Cancel")
        ] {
            model.selectLanguage(language)
            let locale = model.selectedLanguage.locale
            XCTAssertEqual(locale.desktopText(DesktopSection.settings.title), settings)
            XCTAssertEqual(locale.desktopText(DesktopSection.mail.title), mail)
            XCTAssertEqual(locale.desktopText("Cancel"), cancel)
            XCTAssertEqual(locale.desktopText("Project 012"), "Project 012")
            let saved = try JSONEncoder().encode(model.settings)
            XCTAssertEqual(try JSONDecoder().decode(HanasandDesktopSettings.self, from: saved).languageCode, language.rawValue)
        }
    }

    func testCatalogParity() throws {
        var keys = Set<String>()
        for code in ["en", "nb", "es"] {
            let url = try XCTUnwrap(Bundle.module.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: code))
            let strings = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url),
                options: [], format: nil) as? [String: String])
            XCTAssertTrue(strings.values.allSatisfy { !$0.isEmpty })
            if code == "en" { keys = Set(strings.keys) }
            XCTAssertTrue(keys == Set(strings.keys))
            for section in DesktopSection.allCases {
                XCTAssertNotNil(strings[section.title])
            }
        }
    }

    @MainActor func testLiveWindow() async throws {
        guard let path = ProcessInfo.processInfo.environment["DESKTOP_LANGUAGE_CAPTURE"] else { throw XCTSkip() }
        _ = NSApplication.shared
        let model = DesktopAgentModel(visualFixture: ())
        model.settings.userID = "Demo"
        model.settings.authToken = "fixture"
        model.profile = DashboardProfile(id: "Demo", name: "Demo Account", username: "demo", avatar: nil, active: true, roles: nil, token: nil, expiresAt: nil)
        model.selectedSection = .settings
        let host = NSHostingView(rootView: DesktopShell().environmentObject(model).frame(width: 1160, height: 760))
        let window = NSWindow(contentRect: CGRect(x: -5000, y: -5000, width: 1160, height: 760),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        for language in [DesktopLanguage.spanish, .norwegian, .english] {
            model.selectLanguage(language)
            try await Task.sleep(for: .milliseconds(400))
            host.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            let data = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: path).appendingPathComponent(language.rawValue + ".png"))
        }
        var chat = DesktopAIConversation(ownerId: "Demo", title: "Weekend plans")
        chat.messages = [DesktopAIMessage(role: "assistant", content: "Two routes through the mountains")]
        model.aiWorkspaceConversations = [chat, DesktopAIConversation(ownerId: "Demo", title: "Voice call")]
        model.selectedSection = .command
        try await Task.sleep(for: .milliseconds(400))
        host.layoutSubtreeIfNeeded()
        let sidebar = CGRect(x: 0, y: 0, width: 260, height: 760)
        let capture = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: sidebar))
        host.cacheDisplay(in: sidebar, to: capture)
        let png = try XCTUnwrap(capture.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: path).appendingPathComponent("chat.png"))
    }
}
