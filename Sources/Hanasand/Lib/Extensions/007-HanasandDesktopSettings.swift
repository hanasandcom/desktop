import AppKit
import ApplicationServices
import Combine
import CryptoKit
import Darwin
import Foundation
import Network
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

extension HanasandDesktopSettings {
    var resolvedAIEndpoint: URL {
        let configured = aiAPIURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: configured), !configured.isEmpty {
            return url
        }

        let path = codexAPIPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return apiBaseURL.normalizedBaseURL.appendingPathComponent(path.isEmpty ? "tools/ai" : path)
    }

    var loopbackSummary: String {
        [
            "website=\(websiteBaseURL)",
            "api=\(apiBaseURL)",
            "internal=\(internalAPIBaseURL)",
            "ai=\(resolvedAIEndpoint.absoluteString)",
            "desktopAgent=\(desktopAgentBaseURL)",
            "server=\(serverBaseURL)",
            "auth=\(authToken.isEmpty ? "missing" : "configured")",
            "userId=\(userID.isEmpty ? "missing" : "configured")",
            "impersonating=\(impersonatingUserID.isEmpty ? "none" : impersonatingUserID)",
        ].joined(separator: "\n")
    }

}
