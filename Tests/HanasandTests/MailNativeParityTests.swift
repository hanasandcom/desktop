import XCTest
@testable import Hanasand

final class MailNativeParityTests: XCTestCase {
    @MainActor
    func testSendKeyIsStableForUncertainRetryAndChangesAfterEditOrNewDraft() {
        let store = MailSendIdempotencyStore()
        let mailbox = "owner@example.test"
        let original = Data("recipient|subject|body".utf8)
        let edited = Data("recipient|edited subject|body".utf8)

        let firstKey = store.idempotencyKey(mailbox: mailbox, payload: original)
        XCTAssertEqual(store.idempotencyKey(mailbox: mailbox, payload: original), firstKey)
        XCTAssertNotEqual(store.idempotencyKey(mailbox: mailbox, payload: edited), firstKey)

        store.beginNewDraft(mailbox: mailbox)
        XCTAssertNotEqual(store.idempotencyKey(mailbox: mailbox, payload: original), firstKey)
    }

    @MainActor
    func testOnlyOneSendPerMailboxCanBeInFlight() {
        let store = MailSendIdempotencyStore()

        XCTAssertTrue(store.beginSend(mailbox: "mailbox-a"))
        XCTAssertTrue(store.isSending(mailbox: "mailbox-a"))
        XCTAssertFalse(store.beginSend(mailbox: "mailbox-a"))
        XCTAssertTrue(store.beginSend(mailbox: "mailbox-b"))

        store.finishSend(mailbox: "mailbox-a")
        XCTAssertFalse(store.isSending(mailbox: "mailbox-a"))
        XCTAssertTrue(store.beginSend(mailbox: "mailbox-a"))
    }

    @MainActor
    func testSuccessfulSendResetsTheNextDraftAfterTheSendFinishes() {
        let store = MailSendIdempotencyStore()
        let mailbox = "owner@example.test"
        let payload = Data("same message".utf8)
        let firstKey = store.idempotencyKey(mailbox: mailbox, payload: payload)
        XCTAssertTrue(store.beginSend(mailbox: mailbox))

        store.beginNewDraft(mailbox: mailbox)
        XCTAssertEqual(store.idempotencyKey(mailbox: mailbox, payload: payload), firstKey)
        store.finishSend(mailbox: mailbox)
        store.beginNewDraft(mailbox: mailbox)
        XCTAssertNotEqual(store.idempotencyKey(mailbox: mailbox, payload: payload), firstKey)
    }

    @MainActor
    func testNavigationLockCoversAnyMailboxSend() {
        let store = MailSendIdempotencyStore()
        XCTAssertFalse(store.isSendingAnyMailbox)
        XCTAssertTrue(store.beginSend(mailbox: "mailbox-a"))
        XCTAssertTrue(store.isSendingAnyMailbox)
        store.finishSend(mailbox: "mailbox-a")
        XCTAssertFalse(store.isSendingAnyMailbox)
    }

    func testSendBudgetMatchesSerializedPayloadAndRejectsOversizedEstimate() throws {
        let attachment = MailDraftAttachment.Payload(name: "a.txt", type: "text/plain", contentBase64: "YQ==", size: 1)
        let payload = Self.sendPayload(attachments: [attachment])
        let encoded = try MailSendPayloadBudget.encodedBody(payload)
        XCTAssertEqual(try MailSendPayloadBudget.estimatedBodyBytes(payload), encoded.count)
        XCTAssertNoThrow(try MailSendPayloadBudget.validateEncodedBody(encoded))

        let oversized = Self.sendPayload(attachments: [
            MailDraftAttachment.Payload(name: "large.bin", type: "application/octet-stream", contentBase64: "", size: 20_000_000),
        ])
        XCTAssertThrowsError(try MailSendPayloadBudget.estimatedBodyBytes(oversized))
    }

    func testOverviewPageURLIsScopedAndRejectsInvalidCursor() throws {
        let url = try MailOverviewPageRequest.makeURL(
            baseURL: "https://api.example.test/api/",
            mailboxUser: "person+shared@example.test",
            mailboxID: "mailbox/one",
            cursor: "message/last?"
        )
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.path, "/api/mail/overview")
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value) }), [
            "mailboxUser": "person+shared@example.test",
            "mailboxId": "mailbox/one",
            "after": "message/last?",
        ])
        XCTAssertThrowsError(try MailOverviewPageRequest.makeURL(baseURL: "https://api.example.test/api", mailboxUser: "u", mailboxID: "inbox", cursor: ""))
        XCTAssertThrowsError(try MailOverviewPageRequest.makeURL(baseURL: "http://api.example.test/api", mailboxUser: "u", mailboxID: "inbox", cursor: "next"))
    }

    func testOverviewCursorAndCanSendPermissionDecode() throws {
        let denied = #"{"mailboxUser":"owner","mailboxes":[],"messages":[],"nextCursor":"older","actor":{"id":"owner","canSend":false}}"#.data(using: .utf8)!
        let overview = try JSONDecoder().decode(MailOverviewEnvelope.self, from: denied)
        XCTAssertEqual(overview.nextCursor, "older")
        XCTAssertFalse(overview.canSend)

        let legacy = #"{"mailboxUser":"owner","mailboxes":[],"messages":[]}"#.data(using: .utf8)!
        XCTAssertTrue(try JSONDecoder().decode(MailOverviewEnvelope.self, from: legacy).canSend)
    }

    func testOverviewPagingAppendsOnlyUnseenMessagesInOrder() throws {
        func message(_ id: String) throws -> MailOverviewEnvelope.Message {
            try JSONDecoder().decode(MailOverviewEnvelope.Message.self, from: #"{"id":"\#(id)","subject":"\#(id)","from":[],"to":[]}"#.data(using: .utf8)!)
        }

        let merged = MailOverviewPageMerge.appending(
            [try message("two"), try message("three"), try message("three")],
            to: [try message("one"), try message("two")]
        )
        XCTAssertEqual(merged.map(\.id), ["one", "two", "three"])
    }

    func testMailReactionSendGuardPreventsDuplicateRepliesAndAllowsRetryAfterFailure() {
        var guardState = MailReactionSendGuard()
        let key = "owner@example.test|message-1|👍"

        XCTAssertTrue(guardState.begin(key: key, alreadyReacted: false))
        XCTAssertFalse(guardState.begin(key: key, alreadyReacted: false), "A second tap while sending must not send another reply")
        guardState.finish(key: key, succeeded: false)
        XCTAssertTrue(guardState.begin(key: key, alreadyReacted: false), "A failed request can be retried")
        guardState.finish(key: key, succeeded: true)
        XCTAssertFalse(guardState.begin(key: key, alreadyReacted: false), "A successful reply must not be sent twice")
        XCTAssertFalse(guardState.begin(key: "owner@example.test|message-2|👍", alreadyReacted: true))
    }

    func testMailReactionURLsAreScopedAndRequireSecureTransport() throws {
        let getURL = try MailReactionRequest.makeURL(
            baseURL: URL(string: "https://api.example.test/api/")!,
            mailboxUser: "person+shared@example.test",
            messageID: "message/one",
            includesMailboxQuery: true
        )
        let getComponents = try XCTUnwrap(URLComponents(url: getURL, resolvingAgainstBaseURL: false))
        XCTAssertEqual(getComponents.percentEncodedPath, "/api/mail/message/message%2Fone/reactions")
        XCTAssertEqual(getComponents.queryItems?.first(where: { $0.name == "mailboxUser" })?.value, "person+shared@example.test")

        let postURL = try MailReactionRequest.makeURL(
            baseURL: URL(string: "https://api.example.test/api/")!,
            mailboxUser: "person+shared@example.test",
            messageID: "message-one",
            includesMailboxQuery: false
        )
        XCTAssertNil(URLComponents(url: postURL, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "mailboxUser" }))
        XCTAssertThrowsError(try MailReactionRequest.makeURL(
            baseURL: URL(string: "http://api.example.test/api")!,
            mailboxUser: "owner",
            messageID: "message-one",
            includesMailboxQuery: false
        ))
    }

    @MainActor
    func testMailReactionIdempotencyKeySurvivesStoreRecreation() {
        let suite = "MailReactionIdempotencyTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = MailReactionIdempotencyStore(defaults: defaults)
        let key = first.key(mailboxUser: "owner@example.test", messageID: "message-1", emoji: "👍")
        let recreated = MailReactionIdempotencyStore(defaults: defaults)

        XCTAssertEqual(recreated.key(mailboxUser: "owner@example.test", messageID: "message-1", emoji: "👍"), key)
        XCTAssertNotEqual(recreated.key(mailboxUser: "owner@example.test", messageID: "message-2", emoji: "👍"), key)
        XCTAssertNotEqual(recreated.key(mailboxUser: "owner@example.test", messageID: "message-1", emoji: "❤️"), key)
    }

    @MainActor
    func testInboxPaginationAllowsOneRequestPerAccountAndFolderScope() {
        let state = MailInboxPaginationState()
        XCTAssertTrue(state.begin(scope: "owner|inbox"))
        XCTAssertTrue(state.isLoading(scope: "owner|inbox"))
        XCTAssertFalse(state.begin(scope: "owner|inbox"))
        XCTAssertTrue(state.begin(scope: "shared|inbox"))
        state.finish(scope: "owner|inbox")
        XCTAssertFalse(state.isLoading(scope: "owner|inbox"))
        XCTAssertTrue(state.isLoading(scope: "shared|inbox"))
    }

    private static func sendPayload(attachments: [MailDraftAttachment.Payload]) -> MailSendPayload {
        MailSendPayload(
            mailboxUser: "owner@example.test",
            to: "recipient@example.test",
            cc: "",
            bcc: "",
            replyTo: "",
            subject: "Subject",
            textBody: "Body",
            attachments: attachments
        )
    }
}
