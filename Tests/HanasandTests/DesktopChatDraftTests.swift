import XCTest
@testable import Hanasand

private actor DraftEndpoint {
    var revision = ""
    var text = ""
    var files: [[String: Any]] = []
    var parts: [String: String] = [:]
    var writes = 0

    func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.path, "/api/ai/conversations/new/draft")
        XCTAssertEqual(request.value(forHTTPHeaderField: "id"), "test-owner")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let part = query.first(where: { $0.name == "part" })?.value
        let body = try request.httpBody.map { try XCTUnwrap(JSONSerialization.jsonObject(with: $0) as? [String: Any]) }
        var result: [String: Any] = [:]
        if let part {
            if let body {
                let data = try XCTUnwrap(body["data"] as? String)
                XCTAssertLessThanOrEqual(data.count, 393216)
                parts[part] = data
                result = ["ok": true]
            } else {
                result = ["data": try XCTUnwrap(parts[part])]
            }
        } else if let body {
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(body["base"] as? String, revision)
            revision = try XCTUnwrap(body["revision"] as? String)
            text = try XCTUnwrap(body["text"] as? String)
            files = try XCTUnwrap(body["files"] as? [[String: Any]])
            writes += 1
            result = ["revision": revision]
        } else {
            XCTAssertEqual(request.httpMethod, "GET")
            result = ["revision": revision]
            if query.first(where: { $0.name == "since" })?.value != revision {
                result["body"] = ["text": text, "files": files]
            }
        }
        return (try JSONSerialization.data(withJSONObject: result),
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor
final class DesktopChatDraftTests: XCTestCase {
    private func makeClient(_ endpoint: DraftEndpoint) throws -> DesktopAIWorkspaceClient {
        var settings = HanasandDesktopSettings()
        settings.userID = "test-owner"
        settings.authToken = "test-token"
        return try DesktopAIWorkspaceClient(settings: settings, send: { try await endpoint.respond($0) })
    }

    // A pending debounce can own a session's sync slot. Observe changes
    // through the same polling lifecycle as the composer, including retries.
    private func receive(_ draft: DesktopChatDraft, text: String, fileCount: Int) async throws {
        let watcher = Task { await draft.watch() }
        defer { watcher.cancel() }
        let deadline = ContinuousClock.now + .seconds(12)
        while draft.text != text || draft.files.count != fileCount {
            guard ContinuousClock.now < deadline else { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(draft.text, text)
        XCTAssertEqual(draft.files.count, fileCount)
    }

    func testRoundTripPendingFileRestoreAndClearWithoutResubmitting() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let endpoint = DraftEndpoint()
        let client = try makeClient(endpoint)
        let first = DesktopChatDraft(client: client, directory: root.appendingPathComponent("first"))
        let second = DesktopChatDraft(client: client, directory: root.appendingPathComponent("second"))
        first.text = "  linje\næøå ✨ "
        let original = root.appendingPathComponent("photo")
        let bytes = Data(repeating: 114, count: 300_000)
        try bytes.write(to: original)
        first.files = [.init(id: "local", url: original, name: "../../photo.png", type: "image/png")]
        let restored = DesktopChatDraft(client: client, directory: root.appendingPathComponent("first"))
        XCTAssertEqual(restored.text, first.text)
        XCTAssertEqual(restored.files, first.files)
        await first.sync()
        try await receive(second, text: first.text, fileCount: 1)
        let file = try XCTUnwrap(second.files.first)
        XCTAssertTrue(file.url.path.hasPrefix(root.appendingPathComponent("second").path + "/"))
        XCTAssertEqual(try Data(contentsOf: file.url), bytes)
        second.text = "finished elsewhere"
        await second.sync()
        try await receive(first, text: "finished elsewhere", fileCount: 1)
        first.text = ""
        first.files = []
        await first.sync()
        try await receive(second, text: "", fileCount: 0)
        let writes = await endpoint.writes
        XCTAssertEqual(writes, 3)
    }

    func testConflictRequiresNewEditAndSeparatesAccountsAndChats() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let endpoint = DraftEndpoint()
        let client = try makeClient(endpoint)
        let first = DesktopChatDraft(client: client, directory: root.appendingPathComponent("first"))
        let other = DesktopChatDraft(client: client, directory: root.appendingPathComponent("second"))
        first.text = "other device"
        await first.sync()
        other.text = "local"
        await other.sync()
        XCTAssertFalse(other.warning.isEmpty)
        XCTAssertEqual(other.text, "local")
        let remote = await endpoint.text
        XCTAssertEqual(remote, "other device")
        other.text = "decided"
        await other.sync()
        try await receive(first, text: "decided", fileCount: 0)
        let accepted = await endpoint.text
        XCTAssertEqual(accepted, "decided")
        XCTAssertEqual(first.text, "decided")
        var settings = HanasandDesktopSettings()
        let scope = DesktopChatDraft.scope(settings: settings, conversation: nil)
        XCTAssertNotEqual(scope, DesktopChatDraft.scope(settings: settings, conversation: "chat"))
        settings.userID = "other"
        XCTAssertNotEqual(scope, DesktopChatDraft.scope(settings: settings, conversation: nil))
    }
}
