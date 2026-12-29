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

extension Array where Element == AIConnectedClient {
    var readyForRuntime: [AIConnectedClient] {
        filter { client in
            guard let status = client.model?.status?.lowercased() else { return true }
            return status != "error" && status != "preparing" && status != "unavailable"
        }.sorted { lhs, rhs in
            let leftTPS = lhs.model?.tps ?? 0
            let rightTPS = rhs.model?.tps ?? 0
            if leftTPS == rightTPS {
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
            return leftTPS > rightTPS
        }
    }

    var sortedForRuntime: [AIConnectedClient] {
        sorted { lhs, rhs in
            let leftTPS = lhs.model?.tps ?? 0
            let rightTPS = rhs.model?.tps ?? 0
            if leftTPS == rightTPS {
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
            return leftTPS > rightTPS
        }
    }
}
