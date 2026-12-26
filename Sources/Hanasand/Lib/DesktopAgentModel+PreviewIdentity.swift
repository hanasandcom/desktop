import CryptoKit
import Foundation

extension DesktopAgentModel {
    /// Discard preview state when the effective credentials or the linked resource change.
    /// Only a digest reaches SwiftUI identity and task diagnostics.
    var desktopPreviewIdentity: SHA256.Digest {
        let fields = [
            infrastructureIdentity, settings.cdnBaseURL, settings.impersonatingUserID,
            settings.impersonationToken, selectedDashboardPath ?? "", selectedNativeDashboardDetailID,
            selectedNativeDashboardQuery["token"] ?? "", selectedNativeDashboardQuery["run"] ?? ""
        ]
        var digest = SHA256()
        for field in fields {
            digest.update(data: Data("\(field.utf8.count):".utf8))
            digest.update(data: Data(field.utf8))
        }
        return digest.finalize()
    }
}
