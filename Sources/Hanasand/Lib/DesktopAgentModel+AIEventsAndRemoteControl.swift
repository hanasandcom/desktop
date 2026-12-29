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

        if event.type.hasPrefix("prompt_"), let id = event.assistantMessageId ?? event.turnId {
            if isActiveAIEvent(event), let active = pendingChatReply, active.id != id,
               aiMessages.contains(where: { $0.role == .assistant && $0.id == id && !$0.isPending }) { return }
            if interruptedReplies.contains(id) { return }
            if event.type == "prompt_complete" || event.type == "prompt_error" {
                chatSendSockets[id] = nil
                lastChatActivity[id] = nil
            } else if isActiveAIEvent(event) {
                lastChatActivity[id] = Date()
            }
        }
        switch event.type {
        case "conversation_updated":
            applyChatHistoryUpdate(event)
        case "snapshot":
            aiClients = (event.clients ?? []).sortedForRuntime
            updateAISummaryFromClients()
            if selectedAIWorkspaceConversationID != nil, !isRunning {
                Task { [weak self] in
                    await self?.refreshSelectedAIConversationFromServer()
                }
            }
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
        case "image_slots":
            guard let conversationID = event.conversationId, isActiveAIEvent(event),
                  let messageID = event.messageId, messageID.utf8.count <= 160,
                  let count = event.count, (0...25).contains(count) else { return }
            handleAIImageSlots(conversationID: conversationID, messageID: messageID, count: count)
        case "image_ready":
            guard let conversationID = event.conversationId, isActiveAIEvent(event),
                  let messageID = event.messageId, let index = event.index, let file = event.file else { return }
            handleAIImageReady(conversationID: conversationID, messageID: messageID, index: index, file: file)
        case "image_preview":
            guard event.conversationId != nil, isActiveAIEvent(event),
                  let messageID = event.messageId, messageID.utf8.count <= 160,
                  let index = event.index, (0..<25).contains(index),
                  let preview = event.preview, preview.utf8.count <= 12_288,
                  preview.hasPrefix("data:image/jpeg;base64,"),
                  let encoded = preview.split(separator: ",", maxSplits: 1).last,
                  Data(base64Encoded: String(encoded)) != nil else { return }
            aiImagePreviews[messageID, default: [:]][index] = preview
        case "prompt_browser":
            guard isActiveAIEvent(event),
                  let conversationID = event.conversationId,
                  let assistantMessageID = event.assistantMessageId,
                  assistantMessageID.utf8.count <= 160,
                  aiMessages.contains(where: { $0.id == assistantMessageID && $0.role == .assistant }),
                  let toolID = event.toolId, !toolID.isEmpty, toolID.utf8.count <= 160,
                  var browser = event.browser, !browser.id.isEmpty, browser.id.utf8.count <= 160,
                  browser.title.utf8.count <= 500, browser.host.utf8.count <= 255,
                  ["live", "closed"].contains(browser.state),
                  browser.cursor.map({ (0..<4096).contains($0.x) && (0..<4096).contains($0.y) && ["ai", "user"].contains($0.source) }) ?? true,
                  browser.favicon.map(isSafeBrowserFavicon) ?? true,
                  browser.frame.map(isSafeLiveBrowserFrame) ?? true else { return }
            var previews = aiBrowserPreviews[assistantMessageID] ?? []
            let existing = previews.firstIndex { $0.browser.id == browser.id && $0.toolID == toolID && $0.conversationID == conversationID }
            if browser.state == "closed" {
                guard let existing else { return }
                browser.frame = previews[existing].browser.frame
                aiBrowserLastPointerSentAt.removeValue(forKey: browser.id)
            }
            guard browser.frame != nil else { return }
            if let existing, browser.favicon == nil { browser.favicon = previews[existing].browser.favicon }
            let preview = AILiveBrowserPreview(
                conversationID: conversationID,
                assistantMessageID: assistantMessageID,
                toolID: toolID,
                browser: browser
            )
            if let index = existing {
                previews[index] = preview
            } else {
                previews.append(preview)
            }
            aiBrowserPreviews[assistantMessageID] = previews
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

    private func isSafeLiveBrowserFrame(_ frame: AISocketBrowser.Frame) -> Bool {
        frame.encoding == "jpeg"
            && frame.image.utf8.count <= 256 * 1024
            && frame.width > 0 && frame.width <= 4096
            && frame.height > 0 && frame.height <= 4096
            && Data(base64Encoded: frame.image) != nil
    }

    private func isSafeBrowserFavicon(_ value: String) -> Bool {
        value.utf8.count <= 32_768
            && ["data:image/png;base64,", "data:image/jpeg;base64,", "data:image/webp;base64,"].contains { value.hasPrefix($0) }
            && Data(base64Encoded: String(value.split(separator: ",", maxSplits: 1).last ?? "")) != nil
    }

    func sendLiveBrowserInput(_ preview: AILiveBrowserPreview, input: [String: Any]) {
        let isSelected = selectedAIWorkspaceConversationID == preview.conversationID
            || (selectedAIWorkspaceConversationID == nil && aiActiveConversationID == preview.conversationID)
        guard preview.browser.state == "live", isSelected,
              let socket = aiSocketTask, aiSocketConnected else { return }
        guard let kind = input["type"] as? String,
              ["click", "move", "scroll", "key", "text"].contains(kind) else { return }
        if kind == "move" {
            let now = Date()
            guard now.timeIntervalSince(aiBrowserLastPointerSentAt[preview.browser.id] ?? .distantPast) >= 0.1 else { return }
            aiBrowserLastPointerSentAt[preview.browser.id] = now
        }
        if ["click", "move"].contains(kind) {
            guard let x = input["x"] as? Int, let y = input["y"] as? Int,
                  let frame = preview.browser.frame,
                  (0..<frame.width).contains(x), (0..<frame.height).contains(y) else { return }
        }
        if kind == "key" {
            guard let key = input["key"] as? String,
                  ["Enter", "Tab", "Escape", "Backspace", "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight"].contains(key) else { return }
        }
        if kind == "text" {
            guard let text = input["text"] as? String, !text.isEmpty, text.utf16.count <= 1024 else { return }
        }
        let payload: [String: Any] = [
            "type": "browser_input",
            "conversationId": preview.conversationID,
            "assistantMessageId": preview.assistantMessageID,
            "toolId": preview.toolID,
            "browserId": preview.browser.id,
            "input": input,
        ]
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        Task { try? await socket.send(.string(text)) }
    }

    func upsertRemoteAIUserMessage(_ message: AISocketUserMessage) {
        let safeFiles = (message.files ?? []).filter {
            !$0.id.isEmpty && $0.id.count <= 160 && $0.name.count <= 240
                && $0.type.lowercased().hasPrefix("image/")
        }.prefix(25)
        let attachments = Array(safeFiles)
        if let index = aiMessages.firstIndex(where: { $0.id == message.id && $0.role == .user }) {
            aiMessages[index].content = message.content
            if !attachments.isEmpty { aiMessages[index].attachments = attachments }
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

    func handleAIImageSlots(conversationID: String, messageID: String, count: Int) {
        if count == 0 {
            aiImageSlotCreatedAt.removeValue(forKey: messageID)
            aiImagePreviews.removeValue(forKey: messageID)
            if let index = aiMessages.firstIndex(where: { $0.id == messageID && $0.role == .user }) {
                aiMessages[index].attachments.removeAll(where: \.isPending)
                if aiMessages[index].content.isEmpty && aiMessages[index].attachments.isEmpty {
                    aiMessages.remove(at: index)
                }
            }
            return
        }
        let placeholders = (0..<count).map { index in
            AIChatAttachment(
                id: "pending:\(messageID):\(index)",
                name: "Image \(index + 1)",
                type: "image/pending",
                isPending: true
            )
        }
        if let index = aiMessages.firstIndex(where: { $0.id == messageID && $0.role == .user }) {
            if aiMessages[index].attachments.count == count,
               aiMessages[index].attachments.allSatisfy({ $0.localURL != nil }) {
                aiImageSlotCreatedAt[messageID] = Date()
                return
            }
            aiMessages[index].attachments = placeholders
        } else {
            aiMessages.append(AIChatMessage(id: messageID, role: .user, content: "", attachments: placeholders))
        }
        aiImageSlotCreatedAt[messageID] = Date()
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000_000)
            self?.clearAIImageSlot(messageID: messageID, conversationID: conversationID)
        }
    }

    func handleAIImageReady(conversationID: String, messageID: String, index: Int, file: AISocketImageFile) {
        guard (0..<25).contains(index), !file.id.isEmpty, file.id.utf8.count <= 160,
              !file.name.isEmpty, file.name.utf8.count <= 240,
              file.type.lowercased().hasPrefix("image/"),
              let messageIndex = aiMessages.firstIndex(where: { $0.id == messageID && $0.role == .user }),
              aiMessages[messageIndex].attachments.indices.contains(index) else { return }
        let localURL = aiMessages[messageIndex].attachments[index].id == file.id
            ? aiMessages[messageIndex].attachments[index].localURL
            : nil
        aiMessages[messageIndex].attachments[index] = AIChatAttachment(
            id: file.id,
            name: file.name,
            type: file.type,
            isPending: false,
            localURL: localURL
        )
        // The sender persists the complete message. Observer slots are transient.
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
        let artifacts = artifacts.prefix(20).compactMap(\.validatedForChat)
        aiLastDuration = elapsedAIRunText(overhead: overhead)
        if let index = responseMessageIndex(assistantMessageId: assistantMessageId) {
            if let content, !content.isEmpty {
                aiMessages[index].content = content
            }
            aiMessages[index].isPending = false
            aiMessages[index].toolProgressLabel = nil
            aiMessages[index].artifacts = artifacts
            persistActiveAIMessage(at: index)
        } else if !artifacts.isEmpty || (content?.isEmpty == false && !aiMessages.contains(where: { $0.role == .assistant && $0.content == content })) {
            aiMessages.append(AIChatMessage(id: assistantMessageId ?? UUID().uuidString, role: .assistant, content: content ?? "", artifacts: artifacts))
            persistActiveAIMessage(at: aiMessages.count - 1)
        }

        if !artifacts.isEmpty {
            for artifact in artifacts.prefix(8) where artifact.kind != "visualization" {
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
        let activity = AIToolActivity(id: activityID, label: String(label.prefix(120)), state: state, targets: Array(targets), reply: event.agentReply)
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
        let readyClients = aiClients.readyForRuntime
        let names = readyClients.map(\.name).filter { !$0.isEmpty }
        aiSummary = names.isEmpty
            ? (aiClients.isEmpty ? "Restarting…" : "Model unavailable")
            : names.joined(separator: ", ")
        if aiSocketConnected && !names.isEmpty { runNextQueuedPrompt() }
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
