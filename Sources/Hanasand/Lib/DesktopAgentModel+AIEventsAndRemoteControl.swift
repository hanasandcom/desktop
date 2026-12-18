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

    func handleAISocketText(_ text: String) async {
        guard let data = text.data(using: .utf8),
              let event = try? JSONDecoder().decode(AISocketEvent.self, from: data) else {
            return
        }

        switch event.type {
        case "snapshot":
            aiClients = (event.clients ?? []).sortedForRuntime
            updateAISummaryFromClients()
        case "update":
            if let client = event.client {
                upsertAIClient(client)
                updateAISummaryFromClients()
            }
        case "prompt_started":
            guard isActiveAIEvent(event) else { return }
            aiActiveConversationID = event.conversationId
            if let message = event.userMessage {
                upsertRemoteAIUserMessage(message)
            }
            ensureActiveAIResponse(conversationId: event.conversationId, assistantMessageId: event.assistantMessageId ?? event.turnId)
            if !aiMessages.isEmpty { isRunning = true }
        case "prompt_tool":
            guard isActiveAIEvent(event) else { return }
            aiActiveConversationID = event.conversationId
            updateActiveAIProgress(event)
        case "prompt_delta":
            guard isActiveAIEvent(event) else { return }
            aiActiveConversationID = event.conversationId
            appendToActiveAIResponse(event.delta ?? "", assistantMessageId: event.assistantMessageId ?? event.turnId)
        case "prompt_complete":
            guard isActiveAIEvent(event) else { return }
            aiActiveConversationID = event.conversationId
            finishActiveAIResponse(content: event.content, artifacts: event.artifacts ?? [], overhead: event.overhead,
                                   assistantMessageId: event.assistantMessageId ?? event.turnId)
        case "prompt_error":
            guard isActiveAIEvent(event) else { return }
            let message = event.error ?? "The model failed to answer this prompt."
            if let snapshot = rateLimitSnapshot(from: message) {
                applyAIRateLimit(snapshot)
                finishRateLimitedAIResponse()
                return
            }
            appendAITrace(.error, title: "Model error", detail: message)
            failActiveAIResponse(message, assistantMessageId: event.assistantMessageId ?? event.turnId)
        default:
            break
        }
    }

    func upsertRemoteAIUserMessage(_ message: AISocketUserMessage) {
        let safeFiles = (message.files ?? []).filter {
            !$0.id.isEmpty && $0.id.count <= 160 && $0.name.count <= 240
                && $0.type.lowercased().hasPrefix("image/")
        }.prefix(25)
        let attachments = Array(safeFiles)
        if let index = aiMessages.firstIndex(where: { $0.id == message.id && $0.role == .user }) {
            aiMessages[index].content = message.content
            aiMessages[index].attachments = attachments
            return
        }
        aiMessages.append(AIChatMessage(
            id: message.id,
            role: .user,
            content: message.content,
            createdAt: message.createdAt.flatMap(Self.parseAISocketDate) ?? Date(),
            attachments: attachments
        ))
    }

    private static func parseAISocketDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value)
    }

    func isActiveAIEvent(_ event: AISocketEvent) -> Bool {
        guard let conversationId = event.conversationId else {
            return false
        }
        if let selected = selectedAIWorkspaceConversationID {
            return conversationId == selected
        }
        return conversationId == aiActiveConversationID
    }

    func appendToActiveAIResponse(_ delta: String, assistantMessageId: String? = nil) {
        guard !delta.isEmpty else { return }
        if let index = responseMessageIndex(assistantMessageId: assistantMessageId) {
            aiMessages[index].content += delta
        } else {
            aiMessages.append(AIChatMessage(id: assistantMessageId ?? UUID().uuidString.lowercased(), role: .assistant, content: delta, isPending: true))
        }
    }

    func finishActiveAIResponse(content: String?, artifacts: [AIArtifact], overhead: AIOverheadSample?, assistantMessageId: String? = nil) {
        isRunning = false
        aiLastDuration = elapsedAIRunText(overhead: overhead)
        if let index = responseMessageIndex(assistantMessageId: assistantMessageId) {
            if let content, !content.isEmpty {
                aiMessages[index].content = content
            }
            aiMessages[index].isPending = false
            aiMessages[index].toolProgressLabel = nil
            aiMessages[index].artifacts = Array(artifacts.prefix(20))
            persistActiveAIMessage(at: index)
        } else if let content, !content.isEmpty, !aiMessages.contains(where: { $0.role == .assistant && $0.content == content }) {
            aiMessages.append(AIChatMessage(role: .assistant, content: content, artifacts: Array(artifacts.prefix(20))))
            persistActiveAIMessage(at: aiMessages.count - 1)
        }

        if !artifacts.isEmpty {
            for artifact in artifacts.prefix(8) {
                appendAITrace(.file, title: artifact.displayTitle, detail: artifact.displayDetail)
            }
        }
        runNextQueuedPrompt()
    }

    func failActiveAIResponse(_ message: String, assistantMessageId: String? = nil) {
        isRunning = false
        aiLastDuration = elapsedAIRunText()
        if let index = responseMessageIndex(assistantMessageId: assistantMessageId) {
            aiMessages[index].content = message
            aiMessages[index].isPending = false
            aiMessages[index].isError = true
            aiMessages[index].toolProgressLabel = nil
            persistActiveAIMessage(at: index)
        } else {
            aiMessages.append(AIChatMessage(role: .assistant, content: message, isError: true))
            persistActiveAIMessage(at: aiMessages.count - 1)
        }
        runNextQueuedPrompt()
    }

    func ensureActiveAIResponse(conversationId: String?, assistantMessageId: String? = nil) {
        if let assistantMessageId, aiMessages.contains(where: { $0.id == assistantMessageId && $0.role == .assistant }) {
            return
        }
        if aiMessages.contains(where: { $0.isPending && $0.role == .assistant }) {
            return
        }

        aiMessages.append(AIChatMessage(
            id: assistantMessageId ?? "\(conversationId ?? UUID().uuidString)-assistant",
            role: .assistant,
            content: "",
            isPending: true
        ))
    }

    func responseMessageIndex(assistantMessageId: String?) -> Int? {
        if let assistantMessageId, let index = aiMessages.firstIndex(where: { $0.id == assistantMessageId && $0.role == .assistant }) {
            return index
        }
        return aiMessages.lastIndex(where: { $0.isPending && $0.role == .assistant })
    }

    func updateActiveAIProgress(_ event: AISocketEvent) {
        let index: Int
        if let responseIndex = responseMessageIndex(assistantMessageId: event.assistantMessageId ?? event.turnId) {
            index = responseIndex
        } else {
            let id = event.assistantMessageId ?? event.turnId ?? UUID().uuidString.lowercased()
            aiMessages.append(AIChatMessage(id: id, role: .assistant, content: "", isPending: true))
            index = aiMessages.count - 1
        }
        let label = (event.toolProgressLabel ?? "Working")
            .replacingOccurrences(of: "[\\u{0000}-\\u{001F}\\u{007F}]", with: " ", options: .regularExpression)
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let activityID = event.toolId ?? "activity-\(aiMessages[index].toolActivities.count + 1)"
        let targets = (event.toolTargets ?? []).filter { $0.type == "vm" || $0.type == "host" }.prefix(100).map { target in
            AIToolActivityTarget(
                id: String(target.id.prefix(160)),
                name: target.name.replacingOccurrences(of: "[\\u{0000}-\\u{001F}\\u{007F}]", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines).prefix(160).description,
                type: target.type,
                state: target.state?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80).description,
                canManage: target.canManage
            )
        }
        let state = ["completed", "error"].contains(event.toolState ?? "") ? event.toolState! : "running"
        let activity = AIToolActivity(id: activityID, label: String(label.prefix(120)), state: state, targets: Array(targets))
        if let activityIndex = aiMessages[index].toolActivities.firstIndex(where: { $0.id == activityID }) {
            aiMessages[index].toolActivities[activityIndex] = activity
        } else {
            aiMessages[index].toolActivities.append(activity)
        }
        aiMessages[index].toolProgressLabel = state == "running" ? activity.label : nil
        aiMessages[index].isPending = true
        persistActiveAIMessage(at: index)
    }

    func persistActiveAIMessage(at index: Int) {
        guard aiMessages.indices.contains(index), let conversationID = aiActiveConversationID else { return }
        queueAIWorkspaceMessagePersistence(aiMessages[index], conversationID: conversationID)
    }

    func elapsedAIRunText(overhead: AIOverheadSample? = nil) -> String {
        if let totalMs = overhead?.stages?["totalMs"] {
            return formatMilliseconds(totalMs)
        }
        guard let aiRunStartedAt else { return "unknown duration" }
        return formatMilliseconds(Date().timeIntervalSince(aiRunStartedAt) * 1000)
    }

    func appendAITrace(_ kind: AITraceEvent.Kind, title: String, detail: String) {
        aiTrace.append(AITraceEvent(kind: kind, title: title, detail: detail))
        if aiTrace.count > 80 {
            aiTrace.removeFirst(aiTrace.count - 80)
        }
    }

    func upsertAIClient(_ client: AIConnectedClient) {
        if let index = aiClients.firstIndex(where: { $0.name == client.name }) {
            aiClients[index] = client
        } else {
            aiClients.append(client)
        }
        aiClients = aiClients.sortedForRuntime
    }

    func updateAISummaryFromClients() {
        let names = aiClients.map(\.name).filter { !$0.isEmpty }
        aiSummary = names.isEmpty ? (aiSocketConnected ? "No connected models" : "Not connected") : names.joined(separator: ", ")
    }

    func openVPN() {
        currentTaskState = "Opening VPN"
        guard let url = URL(string: settings.vpnURLScheme) else {
            append(meta: "VPN", body: "Invalid VPN URL scheme.", kind: .error)
            recordRun(title: "VPN error", detail: "Invalid VPN URL scheme", kind: .error)
            currentTaskState = "Idle"
            return
        }
        NSWorkspace.shared.open(url)
        append(meta: "VPN", body: url.absoluteString, kind: .command)
        recordRun(title: "VPN", detail: url.absoluteString, kind: .command)
        currentTaskState = "Idle"
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            await self?.checkServerReachability(silent: true)
        }
    }

    func openWebsite(path: String, label: String) {
        let normalizedPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let url = settings.websiteBaseURL.normalizedBaseURL.appendingPathComponent(normalizedPath)
        openURL(url.absoluteString, label: label)
    }

    func recordUIEvent(meta: String, body: String, kind: AgentEvent.Kind = .note) {
        append(meta: meta, body: body, kind: kind)
    }
}
