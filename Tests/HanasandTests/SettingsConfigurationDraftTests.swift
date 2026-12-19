import XCTest
@testable import Hanasand

final class SettingsConfigurationTests: XCTestCase {
    func testSavedLanguagePreservesAccountAndWorkspace() throws {
        let legacy = """
        {"userID":"current-user","selectedOrganizationID":"organization-current","languageCode":"es"}
        """
        let settings = try JSONDecoder().decode(HanasandDesktopSettings.self, from: Data(legacy.utf8))
        XCTAssertEqual(settings.languageCode, "es")
        XCTAssertEqual(settings.userID, "current-user")
        XCTAssertEqual(settings.selectedOrganizationID, "organization-current")
        XCTAssertEqual(settings.apiBaseURL, HanasandDesktopSettings().apiBaseURL)
    }

    func testManagedDefaultsUseSecureTransportAndAllowMissingOptionalServer() throws {
        let settings = HanasandDesktopSettings()
        XCTAssertTrue(settings.serverBaseURL.isEmpty)
        for endpoint in [settings.websiteBaseURL, settings.apiBaseURL, settings.internalAPIBaseURL,
                         settings.cdnBaseURL, settings.resolvedAIEndpoint.absoluteString] {
            let url = try XCTUnwrap(URL(string: endpoint))
            XCTAssertEqual(url.scheme, "https")
            XCTAssertNotNil(url.host)
        }
    }
}
