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
        if let argument = CommandLine.arguments.first(where: {
            $0 == "--hanasand-review-route=chat-vm-targets" ||
            $0 == "--hanasand-review-route=chat-vm-targets-scrolled"
        }) {
            let fixture = DesktopAgentModel(visualFixture: ())
            fixture.appearancePreference = .obsidian
            fixture.settings.authToken = "visual-review-only"
            fixture.settings.userID = "visual-review"
            fixture.selectedSection = .command
            fixture.visualFixtureScrolledAIResults = argument.hasSuffix("-scrolled")
            let names = [
                "aaSylh", "BAKdod", "BPSZMk", "CKPGeC", "codex-mouiw0", "codex-mouiy4",
                "czJEFu", "original-cs2", "pd-desktop-check-1227", "QLmYWM", "quickhello1219",
                "QzeOSA", "rKXcFL", "rULrzt", "Smnpva", "testchillern", "tuatara-one-kingston",
                "turtle-one-duda",
            ]
            let targets = names.enumerated().map { index, name in
                AIToolActivityTarget(
                    id: name,
                    name: name,
                    type: "vm",
                    state: index == 8 ? "running" : "stopped",
                    canManage: true
                )
            }
            fixture.aiMessages = [
                AIChatMessage(
                    id: "visual-review-question",
                    role: .user,
                    content: "which vms do I have access to?",
                    createdAt: Date(timeIntervalSince1970: 1_798_392_119)
                ),
                AIChatMessage(
                    id: "visual-review-answer",
                    role: .assistant,
                    content: "I found 18 VMs. Scroll the list below to see the remaining machines.",
                    createdAt: Date(timeIntervalSince1970: 1_798_392_120),
                    toolActivities: [AIToolActivity(id: "visual-vm-inventory", label: "VM inventory", state: "completed", targets: targets)]
                ),
            ]
            return fixture
        }
        let reviewSections: [String: DesktopSection] = [
            "top-chat": .command,
            "history-wheel": .command,
            "top-mail": .mail,
            "top-gallery": .images,
            "gallery-scrolled": .images,
            "gallery-recent": .images,
            "gallery-images": .images,
            "gallery-favorites": .images,
            "gallery-videos": .images,
            "gallery-trash": .images,
            "gallery-no-matches": .images,
            "gallery-loading": .images,
            "top-infra": .server,
            "sidebar-search-empty": .server,
            "sidebar-search-mail": .server,
            "top-workspace": .browser,
            "top-updates": .updates,
            "top-control": .control,
            "top-projects": .ide,
            "top-documents": .documents,
            "top-settings": .settings,
        ]
        if let argument = CommandLine.arguments.first(where: {
            $0.hasPrefix("--hanasand-review-route=")
        }), let section = reviewSections[String(argument.dropFirst("--hanasand-review-route=".count))] {
            let fixture = DesktopAgentModel(visualFixture: ())
            fixture.appearancePreference = .obsidian
            fixture.settings.authToken = "visual-review-only"
            fixture.settings.userID = "visual-review"
            if argument == "--hanasand-review-route=top-infra" {
                fixture.prepareVisualHostOverviewFixture()
                fixture.prepareVisualVMInventoryFixture()
            }
            if section == .mail {
                // Mirror DesktopSession._visualReviewResponse. The normal Mail
                // task intentionally never contacts the server in review mode.
                let response = """
                {
                  "actor":{"id":"visual-review","canSend":true},
                  "mailboxUser":"visual-review","mailboxAddress":"visual-review@example.invalid",
                  "selectedMailboxId":"inbox","accessibleAccounts":[],"filters":[],"nextCursor":"",
                  "mailboxes":[{"id":"inbox","name":"Inbox","role":"inbox"},{"id":"sent","name":"Sent","role":"sent"}],
                  "messages":[
                    {"id":"review-message-1","subject":"Welcome to Hanasand","preview":"A local visual review message.",
                     "from":[{"email":"review@example.invalid","name":"Visual Review"}],
                     "to":[{"email":"visual-review@example.invalid","name":"You"}],
                     "isRead":false,"receivedAt":"2026-12-28T09:15:00Z"},
                    {"id":"review-message-2","subject":"Desktop review notes","preview":"These messages are synthetic and stay on this device.",
                     "from":[{"email":"team@example.invalid","name":"Hanasand Team"}],
                     "to":[{"email":"visual-review@example.invalid","name":"You"}],
                     "isRead":true,"receivedAt":"2026-12-27T15:40:00Z"}
                  ]
                }
                """
                do {
                    fixture.mailOverview = try JSONDecoder().decode(MailOverviewEnvelope.self, from: Data(response.utf8))
                    fixture.selectedMailboxID = "inbox"
                    fixture.selectedMailAccountUser = "visual-review"
                    fixture.selectedMailMessageID = fixture.mailOverview?.messages.first?.id ?? ""
                    fixture.mailReaderVisible = false
                } catch {
                    preconditionFailure("Invalid local Mail review data: \(error)")
                }
            }
            if argument == "--hanasand-review-route=history-wheel" {
                fixture.aiWorkspaceConversations = (0..<120).map { index in
                    var chat = DesktopAIConversation(id: "history-\(index)", ownerId: "visual-review",
                                                     title: "Conversation \(index + 1)")
                    if index % 3 != 2 {
                        chat.messages = [DesktopAIMessage(id: "message-\(index)", role: "assistant",
                            content: "Preview for conversation \(index + 1)", pending: false,
                            createdAt: "2026-11-29T18:00:00Z")]
                    }
                    return chat
                }
            }
            fixture.selectedSection = section
            return fixture
        }
        let reviewRoutes: [String: (path: String, title: String)] = [
            "top-overview": ("/dashboard", "Overview"),
            "help": ("/faq", "Help"),
            "shared-album": ("/shared/album", "Shared album"),
            "file-preview": ("/cdn/files", "File preview"),
            "service-status": ("/status", "Service status"),
            "vm-inventory": ("/vms", "VMs"),
            "vm-inventory-scrolled": ("/vms", "VMs"),
            "top-shared-album": ("/shared/album", "Shared album"),
            "top-file-preview": ("/cdn/files", "File preview"),
            "top-explore": ("/tools", "Explore"),
            "top-team": ("/organizations/team", "Organization Team"),
            "top-org-settings": ("/organizations/settings", "Organization Settings"),
            "top-findings": ("/findings", "Findings"),
            "top-repositories": ("/repositories", "Repositories"),
            "top-support": ("/support", "Support Desk"),
            "top-notes": ("/notes", "Notes"),
            "top-cases": ("/cases", "Monitoring cases"),
            "top-subscription": ("/subscription", "Subscription"),
            "subscription-active": ("/subscription", "Subscription"),
            "top-logs": ("/logs", "Logs"),
            "top-articles": ("/content/articles", "Articles"),
            "top-help": ("/faq", "Help"),
            "top-activity": ("/activity", "Activity"),
            "top-api-reference": ("/api", "API reference"),
            "top-status": ("/status", "Service status"),
            "top-ai-metrics": ("/system/ai", "AI Metrics"),
            "top-rate-limits": ("/system/rates", "Rate Limits"),
            "top-traffic": ("/traffic", "Traffic"),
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
            if route.path == "/vms" {
                fixture.visualFixtureScrolledVMInventory = argument.hasSuffix("-scrolled")
                fixture.prepareVisualVMInventoryFixture()
            }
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
