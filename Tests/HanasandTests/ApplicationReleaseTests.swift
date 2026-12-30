import Foundation
import XCTest
@testable import Hanasand

private actor ReleaseRequests {
    private var requests: [URLRequest] = []
    private let inventory: Data
    private let result: Data
    init(_ inventory: Data, result: String = #"{"ok":true,"deploymentId":"deploy-new"}"#) {
        self.inventory = inventory
        self.result = Data(result.utf8)
    }
    func send(_ req: URLRequest) -> (Data, URLResponse) {
        requests.append(req)
        return (req.httpMethod == "GET" ? inventory : result,
                HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
    func sent() -> [URLRequest] { requests }
}

final class ApplicationReleaseTests: XCTestCase {
    private func row(_ active: Bool, _ changes: [String: Any] = [:]) -> [String: Any] {
        let code = active ? "a" : "b"
        let data: [String: Any] = [
            "id": active ? "current" : "old", "deployment_id": active ? "d1" : "d0", "conversation_id": "chat",
            "vm_name": "web-1", "vm_created": "once", "environment": "production", "service_name": "docs",
            "repository_id": "repo", "repo": "team/docs", "branch": "main", "created_at": "2026-01-01",
            "image": "sha256:" + String(repeating: code, count: 64), "revision": String(repeating: code, count: 40),
            "config_hash": String(repeating: "a", count: 64), "live": active, "status": active ? "current" : "superseded"
        ]
        return data.merging(changes) { _, new in new }
    }

    private func data(_ rows: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["releases": rows])
    }

    private func inventory(_ rows: [[String: Any]]) throws -> ApplicationReleases {
        try JSONDecoder().decode(ApplicationReleases.self, from: data(rows))
    }

    private func client(_ transport: ReleaseRequests) throws -> DesktopAIWorkspaceClient {
        var settings = HanasandDesktopSettings()
        settings.apiBaseURL = "https://api.hanasand.com/api"
        settings.aiAPIURL = "https://api.hanasand.com/api/tools/ai"
        settings.userID = "user-1"
        settings.authToken = "test-token"
        return try DesktopAIWorkspaceClient(settings: settings, send: { await transport.send($0) })
    }

    func testOnlyCompatibleImageCanReplaceCurrentService() throws {
        let list = try inventory([row(true), row(false)])
        XCTAssertEqual(list.active(in: "chat").count, 1)
        XCTAssertTrue(list.active(in: "other").isEmpty)
        let current = list.releases[0]
        XCTAssertTrue(current.accepts(list.releases[1]))
        let changes: [[String: Any]] = [
            ["id": "../bad"], ["live": true], ["status": "failed"], ["vm_created": "twice"],
            ["vm_name": "other"], ["branch": "dev"], ["repository_id": "other"], ["repo": "team/other"],
            ["environment": "staging"], ["service_name": "proxy"], ["config_hash": String(repeating: "b", count: 64)],
            ["revision": "short"], ["image": current.image], ["image": "latest"]
        ]
        for change in changes {
            XCTAssertFalse(current.accepts(try inventory([row(false, change)]).releases[0]))
        }
        XCTAssertNil(list.confirmed("deploy-new", replacing: current, with: list.releases[1]))
        let restored = try inventory([row(false, ["id": "new", "deployment_id": "deploy-new", "live": true, "status": "current"])])
        XCTAssertNotNil(restored.confirmed("deploy-new", replacing: current, with: list.releases[1]))
    }

    func testHealthReadsTheCurrentDeploymentOnly() async throws {
        let list = try inventory([row(true), row(false)])
        let transport = try ReleaseRequests(data([]), result: #"{"checkedAt":"now","state":"healthy","streak":0,"restarts":2}"#)
        let api = try client(transport)
        let result = try await api.applicationHealth(list.releases[0])
        XCTAssertEqual(result.state, "healthy")
        do {
            _ = try await api.applicationHealth(list.releases[1])
            XCTFail("Previous deployment should be rejected")
        } catch {}
        let sent = await transport.sent()
        XCTAssertEqual(sent.map { $0.url?.path }, ["/api/service-console/d1/verify"])
        XCTAssertEqual(sent.first?.httpMethod, "POST")
    }

    func testRollbackSendsOneConfirmedRequestAfterRefresh() async throws {
        let rows = [row(true), row(false)]
        let list = try inventory(rows)
        let transport = try ReleaseRequests(data(rows))
        let id = try await client(transport).rollback(current: list.releases[0], target: list.releases[1], confirmation: "rollback web-1")
        XCTAssertEqual(id, "deploy-new")
        let requests = await transport.sent()
        XCTAssertEqual(requests.map { $0.url!.path }, ["/api/ai/release-controls", "/api/ai/releases/old/rollback"])
        XCTAssertEqual(requests.map(\.httpMethod), ["GET", "POST"])
        let body = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(requests[1].httpBody))
        XCTAssertEqual(body, ["current": "current", "confirm": "rollback web-1", "revision": list.releases[1].revision])
    }

    func testUnconfirmedOrStaleSelectionNeverPostsAndLegacyResponseFailsClosed() async throws {
        let rows = [row(true), row(false)]
        let list = try inventory(rows)
        for (confirmation, payload, count) in [("rollback other", rows, 0), ("rollback web-1", [row(true)], 1), ("rollback web-1", rows, 2)] {
            let transport = try ReleaseRequests(data(payload), result: #"{"release":{"status":"rollback_target"}}"#)
            do {
                _ = try await client(transport).rollback(current: list.releases[0], target: list.releases[1], confirmation: confirmation)
                XCTFail("Unverified rollback accepted")
            } catch {}
            let sent = await transport.sent()
            XCTAssertEqual(sent.count, count)
        }
    }
}
