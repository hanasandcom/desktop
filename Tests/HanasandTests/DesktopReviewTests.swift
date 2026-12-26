#if DEBUG
import SwiftUI
import XCTest
@testable import Hanasand

final class DesktopReviewTests: XCTestCase {
    @MainActor func testWindows() async throws {
        guard let directory = ProcessInfo.processInfo.environment["DESKTOP_REVIEW"] else { throw XCTSkip() }
        _ = NSApplication.shared
        for width in [1340, 860] {
            let model = DesktopAgentModel(visualFixture: ())
            model.settings.userID = "Demo"
            model.settings.authToken = "fixture"
            model.profile = DashboardProfile(id: "Demo", name: "Demo Account", username: "demo", avatar: nil, active: true, roles: nil, token: nil, expiresAt: nil)
            model.selectLanguage(.english)
            model.selectedSection = .settings
            let size = CGSize(width: width, height: 880)
            func shell(_ snapshot: AIMetricsSnapshot?) -> some View {
                DesktopShell().environmentObject(model).environment(\.aiMetricsFixture, snapshot)
                    .frame(width: size.width, height: size.height)
            }
            let host = NSHostingView(rootView: shell(nil))
            let window = DesktopSnapshotWindow(contentRect: CGRect(origin: CGPoint(x: -5000, y: -5000), size: size),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.displayIfNeeded()
            defer { window.orderOut(nil); window.contentView = nil }
            @MainActor func save(_ name: String) async throws {
                try await Task.sleep(for: .milliseconds(360))
                XCTAssertFalse(window.isVisible)
                host.layoutSubtreeIfNeeded()
                let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: image)
                let data = try XCTUnwrap(image.representation(using: .png, properties: [:]))
                try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name)-\(width).png"))
            }
            try await save("sidebar")
            model.selectedSection = .documents
            try await save("documents-empty")
            model.documentPages = [.init(title: "Plan", image: NSImage(systemSymbolName: "map", accessibilityDescription: nil)!)]
            try await save("documents")
            let raw = """
            {"mailboxUser":"Demo","mailboxAddress":"demo@example.com","mailboxes":[{"id":"inbox","name":"Inbox","role":"inbox"}],"selectedMailboxId":"inbox","messages":[
            {"id":"a","subject":"Weekend plans","from":[{"name":"Alex","email":"alex@example.com"}],"to":[],"preview":"The train leaves at nine.","isRead":false,"receivedAt":"2026-12-23T09:30:00Z"},
            {"id":"b","subject":"December notes","from":[{"name":"Sam","email":"sam@example.com"}],"to":[],"preview":"Here are the notes from our last meeting.","isRead":true,"receivedAt":"2026-12-21T14:50:00Z"}]}
            """
            model.mailOverview = try JSONDecoder().decode(MailOverviewEnvelope.self, from: Data(raw.utf8))
            model.selectedMailboxID = "inbox"
            model.selectedSection = .mail
            try await save("mail")
            model.selectedMailMessageIDs = ["a"]
            try await save("mail-selected")
            model.selectedMailMessageIDs = []
            model.mailOverview?.messages = []
            try await save("mail-empty")
            model.selectedSection = .images
            model.imageReviewItems = [.init(url: URL(fileURLWithPath: "/tmp/sample.png"),
                                            image: try XCTUnwrap(NSImage(systemSymbolName: "map", accessibilityDescription: nil)))]
            model.imageReviewStatus = "Imported 1 image."
            model.reviewingLocalImages = true
            try await save("image-review")
            model.selectedDashboardPath = "/system"
            model.selectedSection = .dashboard
            for (path, title, name) in [
                ("/system", "System", "containers-empty"),
                ("/notes", "Notes", "notes"),
                ("/system/ai", "AI models", "models")
            ] {
                model.selectedDashboardTitle = title
                model.selectedDashboardPath = path
                try await save(name)
                if path == "/system/ai" {
                    var snapshot = AIMetricsSnapshot()
                    snapshot.liveState = "Connected"
                    snapshot.clients = try JSONDecoder().decode([AIMetricClient].self, from: Data("""
                    [{"name":"local","displayName":"Studio","modelId":"Demo","profile":"standard","sampledAt":"","model":{"tps":27.5,"generatedTokens":36},"gpu":[{"name":"GPU","load":0.35}]}]
                    """.utf8))
                    host.rootView = shell(snapshot)
                    try await save("models-connected")
                    snapshot.liveState = "Disconnected"
                    host.rootView = shell(snapshot)
                    try await save("models-stale")
                }
                if path == "/notes" {
                    model.notes = try JSONDecoder().decode([DashboardNote].self, from: Data("""
                    [{"id":"1","title":"Plan","content":"Book train tickets","source":"desktop","updated_at":"2026-12-23T09:30:00Z"}]
                    """.utf8))
                    model.selectedNoteID = "1"
                    model.noteDraftTitle = "Plan"
                    model.noteDraftContent = "Book train tickets"
                    try await save("notes-populated")
                }
                if path == "/system" {
                    model.dockerContainers = try JSONDecoder().decode([DashboardDockerContainer].self, from: Data("""
                    [{"id":"123456789abc","name":"example","status":"running","cpu":3,"memory":150},
                     {"id":"456789abcdef","name":"worker","status":"exited","cpu":0,"memory":0}]
                    """.utf8))
                    try await save("containers")
                }
            }
        }
    }
}
#endif
