import XCTest
@testable import Hanasand

final class MailCommandTargetTests: XCTestCase {
    @MainActor private func reader() throws -> DesktopAgentModel {
        let model = DesktopAgentModel(visualFixture: ())
        model.settings.userID = "reader"
        model.settings.authToken = "fixture"
        model.selectedSection = .mail
        model.mailReaderVisible = true
        model.selectedMailboxID = "inbox"
        model.selectedMailAccountUser = "team"
        model.selectedMailMessageID = "a"
        let data = """
        {"mailboxUser":"team","actor":{"id":"reader"},"selectedMailboxId":"inbox","mailboxes":[],"messages":[],
         "selectedMessage":{"id":"a","subject":"Example","from":[],"to":[]}}
        """
        model.mailOverview = try JSONDecoder().decode(MailOverviewEnvelope.self, from: Data(data.utf8))
        return model
    }

    @MainActor func testOnlyOpenReaderInMailCanActOnMessage() throws {
        let model = try reader()
        let target = try XCTUnwrap(MailCommandTarget(model))
        XCTAssertEqual(target.mailboxUser, "team")
        model.selectedDashboardPath = "/mail"
        model.selectedSection = .images
        XCTAssertNil(MailCommandTarget(model))
        model.selectedSection = .dashboard
        XCTAssertEqual(MailCommandTarget(model), target)
        model.routeSearchPresented = true
        XCTAssertNil(MailCommandTarget(model))
        model.routeSearchPresented = false
        model.mailComposerExpanded = true
        XCTAssertNil(MailCommandTarget(model))
        model.mailComposerExpanded = false
        model.mailReaderVisible = false
        XCTAssertNil(MailCommandTarget(model))
    }

    @MainActor func testAccountFolderAndMessageChangesInvalidateMenuTarget() throws {
        let model = try reader()
        XCTAssertNotNil(MailCommandTarget(model))
        model.selectedMailMessageIDs = ["a", "b"]
        XCTAssertNil(MailCommandTarget(model))
        model.selectedMailMessageIDs = []
        model.selectedMailMessageID = "b"
        XCTAssertNil(MailCommandTarget(model))
        model.selectedMailMessageID = "a"
        model.selectedMailboxID = "archive"
        XCTAssertNil(MailCommandTarget(model))
        model.selectedMailboxID = "inbox"
        model.selectedMailAccountUser = "second"
        XCTAssertNil(MailCommandTarget(model))
        model.selectedMailAccountUser = "team"
        model.settings.userID = "other"
        XCTAssertNil(MailCommandTarget(model))
    }
}
