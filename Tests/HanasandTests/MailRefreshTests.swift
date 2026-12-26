import XCTest
import Security
@testable import Hanasand

final class MailRefreshTests: XCTestCase {
    private func page() throws -> MailOverviewEnvelope {
        try JSONDecoder().decode(MailOverviewEnvelope.self, from: Data("""
        {"mailboxUser":"Demo","mailboxes":[],"selectedMailboxId":"inbox","nextCursor":"next","messages":[
        {"id":"a","subject":"Demo","from":[],"to":[],"preview":"","isRead":true}]}
        """.utf8))
    }

    @MainActor func testRetryClearsIssueAndStaleFailureCannotReplaceSuccess() async throws {
        let model = DesktopAgentModel(visualFixture: ())
        let temporary = DesktopDeviceProofError.keychain(errSecInteractionNotAllowed)
        XCTAssertFalse(DesktopDeviceProofError.keychain(errSecAuthFailed).isTemporaryAccessFailure)
        await model.refreshMail(silent: true) { _ in throw temporary }
        XCTAssertTrue(model.mailBackgroundIssue.isEmpty)
        await model.refreshMail(silent: true) { _ in throw temporary }
        XCTAssertFalse(model.mailBackgroundIssue.isEmpty)
        let page = try page()
        await model.refreshMail(silent: true) { _ in
            await model.refreshMail(silent: false) { _ in page }
            throw DesktopDeviceProofError.keyUnavailable
        }
        XCTAssertTrue(model.mailBackgroundIssue.isEmpty)
        XCTAssertNotNil(model.mailLastSuccessAt)
        XCTAssertEqual(model.mailOverview?.messages.first?.id, "a")
    }

    @MainActor func testPageRetentionAndScopeChange() async throws {
        let model = DesktopAgentModel(visualFixture: ())
        let fresh = try page()
        var older = try JSONDecoder().decode(MailOverviewEnvelope.self, from: Data("""
        {"mailboxUser":"Demo","mailboxes":[],"selectedMailboxId":"inbox","messages":[
        {"id":"b","subject":"Older","from":[],"to":[],"preview":"","isRead":true}]}
        """.utf8))
        older.messages.insert(contentsOf: fresh.messages, at: 0)
        model.mailOverview = older
        model.mailHasOlderPages = true
        model.selectedMailMessageIDs = ["b"]
        await model.refreshMail(silent: true) { _ in fresh }
        XCTAssertEqual(model.mailOverview?.messages.map(\.id), ["a", "b"])
        XCTAssertEqual(model.selectedMailMessageIDs, ["b"])
        XCTAssertNil(model.mailOverview?.nextCursor)
        await model.refreshMail(silent: true) { _ in
            model.selectedMailboxID = "other"
            throw DesktopDeviceProofError.keyUnavailable
        }
        XCTAssertTrue(model.mailBackgroundIssue.isEmpty)
    }
}
