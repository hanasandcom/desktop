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
        if CommandLine.arguments.contains("--hanasand-review-route=help") {
            let fixture = DesktopAgentModel(visualFixture: ())
            fixture.appearancePreference = .obsidian
            fixture.settings.authToken = "visual-review-only"
            fixture.settings.userID = "visual-review"
            fixture.selectedSection = .dashboard
            fixture.selectedDashboardPath = "/faq"
            fixture.selectedDashboardTitle = "Help"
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
