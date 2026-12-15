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

extension DesktopAgentModel {

    static func commandPayload(after prefix: String, in command: String) -> String? {
        guard command.hasPrefix(prefix) else { return nil }
        return String(command.dropFirst(prefix.count))
    }

    func runServerAction(_ path: String) async {
        guard !isRunningServerAction else { return }
        guard !settings.serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            serverActionStatus = "Server not configured"
            serverSummary = "Configure an HTTPS or private-LAN management plane before running server actions."
            append(meta: "Server", body: serverSummary, kind: .error)
            return
        }
        isRunningServerAction = true
        serverActionStatus = "Preparing \(path)"
        currentTaskState = "Running server action"
        defer {
            isRunningServerAction = false
            currentTaskState = "Idle"
        }
        guard await ensureServerReachableForAction("Server action") else {
            serverActionStatus = "Blocked"
            return
        }
        serverActionStatus = "Running \(path)"
        do {
            let text = try await requestText(
                settings.serverBaseURL.normalizedBaseURL.appendingPathComponent(path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))),
                method: "POST",
                authenticated: hasHanasandAuth
            )
            serverSummary = text.isEmpty ? "Done" : String(text.prefix(900))
            serverActionStatus = "Completed \(path)"
            append(meta: "Server", body: serverSummary, kind: .command)
            recordRun(title: "Server", detail: path, kind: .command)
        } catch {
            serverSummary = friendlyServerError(error, target: settings.serverBaseURL)
            serverActionStatus = "Failed \(path)"
            append(meta: "Server", body: serverSummary, kind: .error)
            recordRun(title: "Server error", detail: serverSummary, kind: .error)
        }
    }
}
