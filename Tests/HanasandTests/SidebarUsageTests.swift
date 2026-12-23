import XCTest
@testable import Hanasand

final class SidebarUsageTests: XCTestCase {
    func testMinuteWindow() {
        let now = Date()
        var usage = DesktopChatUsage()
        XCTAssertEqual(usage.count(at: now), 0)
        for i in 0..<6 { usage.record(at: now.addingTimeInterval(Double(i))) }
        XCTAssertEqual(usage.fraction(at: now.addingTimeInterval(59), quota: nil), 0.6)
        XCTAssertEqual(usage.count(at: now.addingTimeInterval(60)), 0)
        usage.record(at: now.addingTimeInterval(65))
        XCTAssertEqual(usage.count(at: now.addingTimeInterval(66)), 1)
    }

    func testServerDailyUsageWinsUntilReset() {
        let now = Date()
        let response = HTTPURLResponse(url: URL(string: "https://example.org")!, statusCode: 200, httpVersion: nil,
            headerFields: ["x-api-key-rate-limit-day": "80", "x-api-key-rate-limit-day-remaining": "20"])!
        let client = HanasandAIClient(apiURL: response.url!, token: "", userId: "")
        var quota = try? client.decodeResponse(data: Data("ok".utf8), response: response).quota
        let usage = DesktopChatUsage()
        XCTAssertEqual(usage.fraction(at: now, quota: quota), 0.75)
        quota?.dailyResetAt = now
        XCTAssertEqual(usage.fraction(at: now, quota: quota), 0)
    }
}
