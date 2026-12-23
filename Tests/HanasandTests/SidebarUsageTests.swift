import XCTest
@testable import Hanasand

final class SidebarUsageTests: XCTestCase {
    private func allowance(_ json: String, now: Date = .distantPast) throws -> ChatAllowance? {
        let account = try JSONDecoder().decode(AccountSubscriptionEnvelope.self, from: Data(json.utf8))
        return ChatAllowance(account: account, now: now)
    }

    func testSubscriptionBeforeCreditsAndDailyReset() throws {
        let json = """
        {"subscription":{"planId":"pro","status":"active","cancelAtPeriodEnd":false},"credits":42,"aiCoverage":"subscription",
         "quotas":[{"key":"searchesPerDay","limit":100,"remaining":15},
                   {"key":"aiMessagesPerDay","limit":80,"used":30,"remaining":50,"resetsAt":"2026-12-24T00:00:00.000Z"}]}
        """
        let daily = try XCTUnwrap(allowance(json))
        XCTAssertEqual(daily.used, 30)
        XCTAssertEqual(daily.fraction, 0.375)
        XCTAssertEqual(daily.credits, 42)
        XCTAssertEqual(daily.source(Locale(identifier: "en")), "Covered by your Pro subscription")
        XCTAssertNil(try allowance(json, now: .distantFuture))
        XCTAssertEqual(Locale(identifier: "nb").desktopText("Manage usage"), "Administrer bruk")
    }

    func testCreditCoverageAfterDailyLimit() throws {
        let json = """
        {"credits":9,"aiCoverage":"credits","quotas":[{"key":"aiMessagesPerDay","limit":80,"used":80,"remaining":0}]}
        """
        let daily = try XCTUnwrap(allowance(json))
        XCTAssertEqual(daily.fraction, 1)
        XCTAssertEqual(daily.credits, 9)
        XCTAssertEqual(daily.source(Locale(identifier: "en")), "Using credits")
    }

    func testNoLocalEstimateOrUnrelatedQuota() throws {
        XCTAssertNil(try allowance("{}"))
        XCTAssertNil(try allowance(#"{"quotas":[{"key":"searchesPerDay","limit":100,"used":85,"remaining":15}]}"#))
        XCTAssertNil(try allowance(#"{"quotas":[{"key":"aiMessagesPerDay","limit":80,"used":40,"remaining":50}]}"#))
        let daily = try XCTUnwrap(allowance(#"{"quotas":[{"key":"aiMessagesPerDay","limit":80,"used":0,"remaining":80}]}"#))
        XCTAssertNil(daily.credits)
        XCTAssertNil(daily.source(Locale(identifier: "en")))
    }
}

extension SidebarUsageTests {
    @MainActor func testBetaUsageMessageFollowsAppLanguage() {
        let key = SidebarUsageButton.betaMessage
        XCTAssertEqual(Locale(identifier: "en").desktopText(key), "Usage is unlimited during Beta testing.")
        XCTAssertEqual(Locale(identifier: "nb").desktopText(key), "Bruken er ubegrenset under betatestingen.")
        XCTAssertEqual(Locale(identifier: "es").desktopText(key), "El uso es ilimitado durante las pruebas beta.")
    }
}
