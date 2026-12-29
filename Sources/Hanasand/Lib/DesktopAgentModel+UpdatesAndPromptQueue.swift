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

    func startRemoteCodexWorkerIfAvailable() {
        guard ProcessInfo.processInfo.environment["HANASAND_DESKTOP_START_CODEX_WORKER"] == "1" else {
            append(meta: "Codex worker", body: "Remote worker is idle. Set HANASAND_DESKTOP_START_CODEX_WORKER=1 to enable local prompt polling.", kind: .note)
            return
        }
        guard codexWorkerProcess?.isRunning != true else { return }
        let environment = ProcessInfo.processInfo.environment
        let repositoryPath = environment["HANASAND_DESKTOP_REPO_ROOT"] ?? FileManager.default.currentDirectoryPath
        let repositoryURL = URL(fileURLWithPath: repositoryPath, isDirectory: true)
        let scriptPath = repositoryURL.appendingPathComponent("scripts/codex-remote-worker.sh").path
        guard FileManager.default.isExecutableFile(atPath: scriptPath) else {
            append(meta: "Codex worker", body: "Remote Codex worker script was not found. Set HANASAND_DESKTOP_REPO_ROOT to the desktop repository path.", kind: .error)
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: scriptPath)
        process.currentDirectoryURL = repositoryURL
        process.environment = ProcessInfo.processInfo.environment.merging([
            "HANASAND_CODEX_POLL_SECONDS": "2",
        ]) { _, new in new }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            codexWorkerProcess = process
            append(meta: "Codex worker", body: "Remote phone-to-Codex worker is running.", kind: .change)
        } catch {
            append(meta: "Codex worker failed", body: error.localizedDescription, kind: .error)
        }
    }

    func checkForUpdates(automatic: Bool = false) async {
        guard !updateStatus.isBusy else { return }
        updateStatus = .checking(message: "Checking")
        var downloadedPath: URL?

        do {
            let currentVersion = effectiveInstalledVersion
            let client = AppUpdateClient()
            let manifest = try await client.fetchManifest(currentVersion: currentVersion)
            updateManifest = manifest
            updateHistory = (try? await client.fetchHistory()) ?? updateHistory

            guard manifest.updateAvailable else {
                if manifest.hasNewerVersion(than: currentVersion) {
                    updateStatus = .unavailable(message: "Update feed is live. Version \(manifest.latestVersion) is listed, but no packaged desktop build is published yet.")
                } else if !backgroundInstalledUpdateVersion.isEmpty {
                    updateStatus = .ready(message: "Version \(backgroundInstalledUpdateVersion) is installed. Relaunching Hanasand…")
                    relaunchHanasandAfterUpdate(at: Bundle.main.bundleURL)
                } else {
                    updateStatus = .upToDate(message: "Version \(Self.appVersion).")
                }
                return
            }

            updateStatus = .downloading(message: "Downloading \(manifest.latestVersion)")
            let stagedPath = try await client.download(manifest: manifest)
            downloadedPath = stagedPath
            stagedUpdatePath = stagedPath.path
            updateStatus = .installing(message: "Installing \(manifest.latestVersion)")
            let installedApp = try await client.installDownloadedApp(from: stagedPath)
            rememberBackgroundInstalledUpdate(version: manifest.latestVersion)
            stagedUpdatePath = installedApp.path
            updateStatus = .ready(message: "Version \(manifest.latestVersion) is installed. Relaunching Hanasand…")
            append(meta: "Update installed", body: "\(manifest.latestVersion) -> \(installedApp.path)", kind: .change)
            relaunchHanasandAfterUpdate(at: installedApp)
        } catch {
            if let downloadedPath {
                stagedUpdatePath = downloadedPath.path
                updateStatus = .ready(message: "Downloaded update is ready. Install failed: \(error.localizedDescription)")
            } else if Self.isNetworkUnavailable(error) {
                updateStatus = .failed(message: "Server unavailable")
            } else {
                updateStatus = .failed(message: error.localizedDescription)
            }
            if !automatic {
                append(meta: "Update failed", body: error.localizedDescription, kind: .error)
            }
        }
    }

    static func isNetworkUnavailable(_ error: Error) -> Bool {
        if case UpdateError.httpStatus(let status) = error, [502, 503, 504].contains(status) {
            return true
        }

        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .timedOut:
                return true
            default:
                return false
            }
        }

        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return true
        }

        let message = error.localizedDescription.lowercased()
        return message.contains("could not connect")
            || message.contains("timed out")
            || message.contains("offline")
            || message.contains("not connected")
            || message.contains("could not resolve host")
            || message.contains("network")
    }

    func rememberBackgroundInstalledUpdate(version: String) {
        guard version.isNewerVersion(than: Self.appVersion) else {
            backgroundInstalledUpdateVersion = ""
            UserDefaults.standard.removeObject(forKey: Self.backgroundInstalledUpdateVersionKey)
            return
        }
        backgroundInstalledUpdateVersion = version
        UserDefaults.standard.set(version, forKey: Self.backgroundInstalledUpdateVersionKey)
    }

    func revealStagedUpdate() {
        guard let stagedUpdatePath else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: stagedUpdatePath)])
    }

    func relaunchHanasandAfterUpdate(at appURL: URL) {
        let currentProcessID = ProcessInfo.processInfo.processIdentifier
        let relauncher = Process()
        relauncher.executableURL = URL(fileURLWithPath: "/bin/sh")
        relauncher.arguments = [
            "-c",
            "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done\nexec /usr/bin/open -n -a \"$2\"",
            "hanasand-update-relauncher",
            String(currentProcessID),
            appURL.path,
        ]
        relauncher.standardOutput = FileHandle.nullDevice
        relauncher.standardError = FileHandle.nullDevice

        do {
            try relauncher.run()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                NSApp.terminate(nil)
            }
        } catch {
            updateStatus = .ready(message: "Version \(backgroundInstalledUpdateVersion) is installed and will be used next time you restart the app.")
            append(meta: "Update relaunch failed", body: error.localizedDescription, kind: .error)
        }
    }

    func submitPrompt() {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isRunning else { return }
        prompt = ""
        runPrompt(trimmed)
    }

    func queuePrompt() {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        schedulePrompt(trimmed)
        prompt = ""
        if !isRunning && !isAIRateLimited {
            runNextQueuedPrompt()
        }
    }

    private var promptScope: [String] {
        [settings.userID, userIDForRequests, selectedOrganizationID, selectedAIWorkspaceConversationID ?? ""]
    }

    var currentPromptQueue: [QueuedPrompt] {
        promptQueue.filter { $0.scope == promptScope }
    }

    func schedulePrompt(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if selectedAIWorkspaceConversationID == nil {
            selectedAIWorkspaceConversationID = UUID().uuidString.lowercased()
        }
        promptQueue.append(QueuedPrompt(text: trimmed, scope: promptScope))
        append(meta: "Queued", body: trimmed, kind: .note)
    }

    func updateQueuedPrompt(_ item: QueuedPrompt, text: String) {
        guard let index = promptQueue.firstIndex(where: { $0.id == item.id }) else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            promptQueue.remove(at: index)
        } else {
            promptQueue[index].text = trimmed
        }
    }

    func promoteQueuedPromptAfterNextTool(_ item: QueuedPrompt) {
        guard let index = promptQueue.firstIndex(where: { $0.id == item.id }) else { return }
        let next = promptQueue.remove(at: index)
        promptQueue.insert(next, at: 0)
        append(meta: "Scheduled next", body: next.text, kind: .note)
        if !isRunning && !isAIRateLimited {
            runNextQueuedPrompt()
        }
    }

    func runNextQueuedPrompt() {
        guard aiSocketConnected, aiSocketTask != nil, !aiClients.readyForRuntime.isEmpty, aiPromptImages.isEmpty, pendingChatReply == nil, !isRunning, !isAIRateLimited, let next = currentPromptQueue.first else { return }
        promptQueue.removeAll { $0.id == next.id }
        submitAIChatPrompt(next.text)
        if !isRunning {
            runNextQueuedPrompt()
        }
    }

    func forceQueuedPrompt(_ item: QueuedPrompt) {
        guard item.scope == promptScope else { return }
        guard let index = promptQueue.firstIndex(where: { $0.id == item.id }) else { return }
        let next = promptQueue.remove(at: index)
        if isRunning {
            promptQueue.insert(next, at: 0)
            append(meta: "Queued next", body: next.text, kind: .note)
        } else {
            if isAIRateLimited {
                promptQueue.insert(next, at: 0)
            } else {
                submitAIChatPrompt(next.text)
            }
        }
    }

    func moveQueuedPrompt(_ item: QueuedPrompt, direction: Int) {
        guard let index = promptQueue.firstIndex(where: { $0.id == item.id }) else { return }
        let target = index + direction
        guard promptQueue.indices.contains(target) else { return }
        promptQueue.swapAt(index, target)
    }
}
