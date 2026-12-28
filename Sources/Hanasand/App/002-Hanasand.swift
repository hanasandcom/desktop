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
            "chat-history-scrolled": .command,
            "chat-tools-expanded": .command,
            "chat-tools-compact": .command,
            "top-mail": .mail,
            "mail-sent": .mail,
            "mail-unread": .mail,
            "mail-starred": .mail,
            "mail-selected": .mail,
            "mail-multiselect": .mail,
            "mail-search": .mail,
            "top-gallery": .images,
            "gallery-recent": .images,
            "gallery-favorites": .images,
            "gallery-images": .images,
            "gallery-videos": .images,
            "gallery-trash": .images,
            "gallery-search-empty": .images,
            "gallery-populated": .images,
            "gallery-oldest": .images,
            "top-infra": .server,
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
            fixture.selectedSection = section
            if section == .mail {
                let sent = argument.hasSuffix("=mail-sent")
                let messages = #"""
                [
                  {"id":"review-message-1","subject":"Welcome to Hanasand","preview":"A local visual review message.",
                   "from":[{"email":"review@example.invalid","name":"Visual Review"}],
                   "to":[{"email":"visual-review@example.invalid","name":"You"}],"isRead":false,"receivedAt":"2026-12-28T09:15:00Z"},
                  {"id":"review-message-2","subject":"Desktop review notes","preview":"These messages are synthetic and stay on this device.",
                   "from":[{"email":"team@example.invalid","name":"Hanasand Team"}],
                   "to":[{"email":"visual-review@example.invalid","name":"You"}],"isRead":true,"receivedAt":"2026-12-27T15:40:00Z"}
                ]
                """#
                fixture.updateTypedDashboardState(from: #"""
                {
                  "actor":{"id":"visual-review","canSend":true},
                  "mailboxAddress":"visual-review@example.invalid","mailboxUser":"visual-review",
                  "selectedMailboxId":"\#(sent ? "sent" : "inbox")",
                  "mailboxes":[{"id":"inbox","name":"Inbox","role":"inbox"},{"id":"sent","name":"Sent","role":"sent"}],
                  "messages":\#(sent ? "[]" : messages),"accessibleAccounts":[],"filters":[],"nextCursor":""
                }
                """#, path: "/mail")
                if argument.hasSuffix("=mail-multiselect") {
                    fixture.selectedMailMessageIDs = ["review-message-1", "review-message-2"]
                }
                if argument.hasSuffix("=mail-selected") { fixture.selectedMailMessageIDs = ["review-message-1"] }
            }
            if section == .command {
                if argument.hasSuffix("chat-tools-expanded") { fixture.aiRightRailMode = .expanded }
                if argument.hasSuffix("chat-tools-compact") { fixture.aiRightRailMode = .compact }
                fixture.prepareVisualChatHistoryFixture(
                    scrolled: argument.hasSuffix("chat-history-scrolled")
                )
            }
            return fixture
        }
        let reviewRoutes: [String: (path: String, title: String)] = [
            "policy-privacy": ("/privacy", "Privacy policy"),
            "policy-terms": ("/terms", "Terms of use"),
            "policy-cookies": ("/cookies", "Cookie policy"),
            "policy-security": ("/security.txt", "Report a security issue"),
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
            "top-repositories": ("/repositories", "Repositories"),
            "top-support": ("/support", "Support Desk"),
            "top-notes": ("/notes", "Notes"),
            "top-cases": ("/cases", "Monitoring cases"),
            "top-logs": ("/logs", "Logs"),
            "top-articles": ("/content/articles", "Articles"),
            "contact": ("/contact", "Contact us"),
            "contact-ready": ("/contact", "Contact us"),
            "contact-sending": ("/contact", "Contact us"),
            "contact-error": ("/contact", "Contact us"),
            "contact-received": ("/contact", "Contact us"),
            "faq-alerts": ("/faq", "Help"),
            "faq-empty": ("/faq", "Help"),
            "top-help": ("/faq", "Help"),
            "top-activity": ("/activity", "Activity"),
            "top-api-reference": ("/api", "API reference"),
            "top-status": ("/status", "Service status"),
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
