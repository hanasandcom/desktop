import SwiftUI
import XCTest
@testable import Hanasand

#if DEBUG
final class MailPanelReviewTests: XCTestCase {
    @MainActor func testDiscardClearsAllDraftFields() {
        let model = DesktopAgentModel(visualFixture: ())
        model.mailComposerExpanded = true
        model.mailComposeTo = "a@example.com"
        model.mailComposeCc = "b@example.com"
        model.mailComposeBcc = "c@example.com"
        model.mailComposeReplyTo = "d@example.com"
        model.mailComposeBody = "Message"
        model.mailComposeSubject = "Subject"
        model.mailDraftAttachments = [.init(name: "demo.txt", type: "text/plain", size: 1, contentBase64: "YQ==")]
        MailNativePanel.discardDraft(model)
        XCTAssertFalse(model.mailComposerExpanded)
        XCTAssertTrue(model.mailDraftAttachments.isEmpty)
        XCTAssertTrue([model.mailComposeTo, model.mailComposeCc, model.mailComposeBcc,
                       model.mailComposeReplyTo, model.mailComposeBody, model.mailComposeSubject].allSatisfy(\.isEmpty))
    }

    @MainActor func testMailPanels() async throws {
        guard let directory = ProcessInfo.processInfo.environment["DESKTOP_REVIEW"] else { throw XCTSkip() }
        _ = NSApplication.shared
        let model = DesktopAgentModel(visualFixture: ())
        model.selectLanguage(.english)
        model.selectedMailboxID = "inbox"
        let raw = """
        {"mailboxUser":"Demo","mailboxAddress":"demo@example.com","accessibleAccounts":[
        {"id":"Demo","name":"Demo","address":"demo@example.com"},
        {"id":"team","name":"Team","address":"team@example.com"}],"mailboxes":[
        {"id":"inbox","name":"Inbox","role":"inbox","unreadEmails":2},
        {"id":"sent","name":"Sent","role":"sent"},
        {"id":"archive","name":"Archive","role":"archive"}],"selectedMailboxId":"inbox","messages":[]}
        """
        let overview = try JSONDecoder().decode(MailOverviewEnvelope.self, from: Data(raw.utf8))
        model.mailOverview = overview
        for (surface, width, height) in [("setup", 480, 500), ("compose", 480, 440), ("folders", 340, 460)] {
            let size = CGSize(width: width, height: height)
            let content = MailNativePanel(reviewSurface: try XCTUnwrap(MailNativePanel.ReviewSurface(rawValue: surface)))
                .environmentObject(model).environment(\.locale, model.selectedLanguage.locale).frame(width: size.width, height: size.height)
            let host = NSHostingView(rootView: content)
            let window = DesktopSnapshotWindow(contentRect: CGRect(origin: CGPoint(x: -5000, y: -5000), size: size),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.displayIfNeeded()
            defer { window.orderOut(nil); window.contentView = nil }
            try await Task.sleep(for: .milliseconds(300))
            host.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            let data = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent("mail-\(surface)-\(width).png"))
        }
    }
}
#endif
