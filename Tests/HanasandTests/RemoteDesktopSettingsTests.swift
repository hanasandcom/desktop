import Foundation
import XCTest
@testable import Hanasand

final class RemoteDesktopSettingsTests: XCTestCase {
    func testRetiredRemoteControlFieldsAreIgnoredAndRemovedOnSave() throws {
        let legacy = """
        {"rdpHost":"windows.local:3389","vncHost":"mac-mini.local:5900",
         "rdpUser":"old-user","remoteDesktopProtocol":"screenSharing","languageCode":"es"}
        """
        let settings = try JSONDecoder().decode(HanasandDesktopSettings.self, from: Data(legacy.utf8))
        XCTAssertEqual(settings.languageCode, "es")
        let encoded = try JSONEncoder().encode(settings)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        for key in ["rdpHost", "vncHost", "rdpUser", "remoteDesktopProtocol"] {
            XCTAssertNil(saved[key], key)
        }
        XCTAssertEqual(saved["languageCode"] as? String, "es")
    }
}
