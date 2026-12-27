import AppKit
import ApplicationServices
import Combine
import CryptoKit
import Darwin
import Foundation
import Network
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

@main
struct Hanasand: App {
    @StateObject var model = Self.makeModel()

    private static func makeModel() -> DesktopAgentModel {
#if DEBUG
        let reviewRoutes: [String: (path: String, title: String)] = [
            "help": ("/faq", "Help"),
            "shared-album": ("/shared/album", "Shared album"),
            "file-preview": ("/cdn/files", "File preview"),
            "service-status": ("/status", "Service status"),
        ]
        if let argument = CommandLine.arguments.first(where: {
            $0.hasPrefix("--hanasand-review-route=")
        }), let route = reviewRoutes[String(argument.dropFirst("--hanasand-review-route=".count))] {
            let fixture = DesktopAgentModel(visualFixture: ())
            fixture.appearancePreference = .obsidian
            fixture.settings.authToken = "visual-review-only"
            fixture.settings.userID = "visual-review"
            fixture.selectedSection = .dashboard
            fixture.selectedDashboardPath = route.path
            fixture.selectedDashboardTitle = route.title
            return fixture
        }
        if CommandLine.arguments.contains("--signed-out-review") ||
            Bundle.main.bundleIdentifier == "com.hanasand.desktop.signed-out-review" {
            let fixture = DesktopAgentModel(visualFixture: ())
            fixture.appearancePreference = .obsidian
            return fixture
        }
#endif
        return DesktopAgentModel()
    }
}
