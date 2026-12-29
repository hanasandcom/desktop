import AppKit
import ApplicationServices
import Combine
import CryptoKit
import Darwin
import Foundation
import Network
import OSLog
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

private struct PreparedAIChatImage: Sendable {
    let index: Int
    let data: Data
    let preview: String
    let preparationMilliseconds: Double

    init(index: Int, data: Data, preview: String, preparationMilliseconds: Double) {
        self.index = index
        self.data = data
        self.preview = preview
        self.preparationMilliseconds = preparationMilliseconds
    }

    init(data: Data, preview: String, preparationMilliseconds: Double) {
        self.init(index: 0, data: data, preview: preview, preparationMilliseconds: preparationMilliseconds)
    }
}

private struct UploadedAIChatImage: Sendable {
    let index: Int
    let attachment: AIChatAttachment
}

extension DesktopAgentModel {
    fileprivate func prepareAIChatImage(_ image: AIChatImageDraft, index: Int, conversationID: String,
                            messageID: String) async throws -> PreparedAIChatImage {
        let preview = try await Task.detached(priority: .userInitiated) {
            try NativeAIChatImageEncoder.encodePreview(image.url)
        }.value
        await sendAIImagePreviewNotice(conversationID: conversationID, messageID: messageID, index: index, preview: preview)
        let started = DispatchTime.now().uptimeNanoseconds
        let data = try await Task.detached(priority: .userInitiated) {
            try NativeAIChatImageEncoder.encode(image.url)
        }.value
        return PreparedAIChatImage(index: index, data: data, preview: preview,
                                   preparationMilliseconds: Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
    }

    fileprivate func uploadAIChatImage(data: Data, image: AIChatImageDraft, index: Int) async throws -> UploadedAIChatImage {
        let uploader = try NativeCDNUploadClient(
            cdnBaseURL: settings.cdnBaseURL.normalizedBaseURL,
            userID: userIDForRequests,
            token: authTokenForRequests
        )
        let uploadStarted = DispatchTime.now().uptimeNanoseconds
        let result = try await uploader.upload(
            data: data,
            name: image.name,
            description: "Private AI chat image",
            type: "image/jpeg",
            restorePrivate: true
        )
        let uploadMilliseconds = Double(DispatchTime.now().uptimeNanoseconds - uploadStarted) / 1_000_000
        Logger(subsystem: "com.hanasand.desktop", category: "AIImageUpload")
            .info("image_upload_ms=\(uploadMilliseconds, format: .fixed(precision: 1))")
        return UploadedAIChatImage(
            index: index,
            attachment: AIChatAttachment(id: result.id, name: image.name, type: "image/jpeg", localURL: image.url)
        )
    }

    func recordAIImagePreparation(_ milliseconds: Double) {
        Logger(subsystem: "com.hanasand.desktop", category: "AIImageUpload")
            .info("image_prepare_ms=\(milliseconds, format: .fixed(precision: 1))")
    }


    func loadAIPage() async {
        checkChatSocket()
        async let models: Void = loadAiModels()
        if selectedAIWorkspaceConversationID != nil {
            await refreshSelectedAIConversationFromServer()
        } else {
            await loadAIConversationHistory()
        }
        await models
        if aiTrace.isEmpty {
            appendAITrace(.system, title: "Runtime", detail: "Connected to the Hanasand model pool and ready to stream chat, tools, timings, and file artifacts.")
        }
    }

    func connectAISocket() {
        if aiSocketTask != nil { return }
        aiSocketReconnectTask?.cancel()
        aiSocketReconnectTask = nil
        guard let url = settings.apiBaseURL.websocketBaseURL?.appendingPathComponent("client/ws/gpt"),
              !settings.userID.isEmpty, !settings.authToken.isEmpty,
              settings.impersonationToken.isEmpty, settings.impersonatingUserID.isEmpty else {
            aiSummary = "Invalid websocket URL"
            appendAITrace(.error, title: "Socket", detail: "Could not derive a websocket URL from \(settings.apiBaseURL).")
            return
        }

        do {
            guard var proofComponents = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                throw DesktopDeviceProofError.invalidRequest
            }
            proofComponents.scheme = "https"
            guard let proofURL = proofComponents.url else { throw DesktopDeviceProofError.invalidRequest }
            var proofRequest = URLRequest(url: proofURL)
            proofRequest.setValue("Bearer \(settings.authToken)", forHTTPHeaderField: "Authorization")
            proofRequest.setValue(settings.userID, forHTTPHeaderField: "id")
            if !selectedOrganizationID.isEmpty && selectedOrganizationID != "personal" {
                proofRequest.setValue(selectedOrganizationID, forHTTPHeaderField: "x-organization-id")
            }
            let signedRequest = try DesktopAuthenticatedRequestProof.enrichIfAuthenticated(
                proofRequest,
                authenticated: true,
                sessionToken: settings.authToken,
                configuredAPIBaseURL: settings.apiBaseURL
            )
            var socketRequest = URLRequest(url: url)
            for header in ["Authorization", "id", "x-organization-id", "dpop", "x-device-proof-url", "x-device-proof-method", "x-device-public-jwk"] {
                if let value = signedRequest.value(forHTTPHeaderField: header) {
                    socketRequest.setValue(value, forHTTPHeaderField: header)
                }
            }
            socketRequest.timeoutInterval = 30
            guard let proof = signedRequest.value(forHTTPHeaderField: "dpop"), !proof.isEmpty else {
                throw DesktopDeviceProofError.invalidRequest
            }
            let auth = try JSONEncoder().encode([
                "type": "auth", "id": settings.userID, "token": settings.authToken, "dpop": proof
            ])
            let task = DesktopAIWorkspaceSession.shared.webSocketTask(with: socketRequest)
            aiSocketTask = task
            aiSocketConnected = false
            aiSummary = aiClients.isEmpty ? "Connecting to model pool" : aiSummary
            task.resume()

            aiReceiveTask?.cancel()
            aiReceiveTask = Task { [weak self] in
                await self?.receiveAISocketMessages(task, auth: String(decoding: auth, as: UTF8.self))
            }
        } catch {
            aiSocketTask = nil
            aiSocketConnected = false
            aiSummary = error.localizedDescription
            appendAITrace(.error, title: "Socket", detail: "Could not authenticate the AI connection.")
        }
    }

    func disconnectAISocket() {
        chatPingID = nil
        aiSocketReconnectTask?.cancel()
        aiSocketReconnectTask = nil
        aiReceiveTask?.cancel()
        aiReceiveTask = nil
        aiSocketTask?.cancel(with: .goingAway, reason: nil)
        aiSocketTask = nil
        aiSocketConnected = false
    }

    func submitAIChatPrompt() {
        submitAIChatPrompt(aiDraft.text, fromComposer: true)
    }

    func submitAppParityTrainingPrompt() {
        submitAIChatPrompt(DesktopAITraining.appParityPrompt, maxTokens: 650, temperature: 0.2)
    }

    func submitDesktopUIAuditPrompt() {
        submitAIChatPrompt(DesktopAITraining.desktopUIAuditPrompt, maxTokens: 850, temperature: 0.2)
    }

    func submitAIChatPrompt(_ rawPrompt: String, fromComposer: Bool = false, maxTokens: Int = 900, temperature: Double = 0.7) {
        let trimmed = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let selectedImages = fromComposer ? aiPromptImages : []
        if selectedImages.contains(where: { !$0.type.hasPrefix("image/") }) {
            aiSummary = "This draft contains files that require the web or mobile app to send. Remove them to send here."
            return
        }
        guard !trimmed.isEmpty || !selectedImages.isEmpty else { return }
        if !selectedImages.isEmpty, (isRunning || isAIRateLimited || !aiSocketConnected || aiSocketTask == nil || aiClients.readyForRuntime.isEmpty) {
            aiSummary = "Connect to a live model before sending images. Your selected images are still attached."
            return
        }
        if isAIRateLimited || !aiSocketConnected || aiSocketTask == nil || aiClients.readyForRuntime.isEmpty {
            schedulePrompt(trimmed)
            if fromComposer {
                aiDraft.text = ""
            }
            return
        }
        if isRunning {
            schedulePrompt(trimmed)
            if fromComposer {
                aiDraft.text = ""
            }
            return
        }
        if fromComposer {
            aiDraft.text = ""
        }

        if selectedImages.isEmpty, handleLocalAIBrowserCommand(trimmed) {
            return
        }
        if selectedImages.isEmpty, let editCommand = IDEEditChatCommand.parse(trimmed) {
            aiMessages.append(AIChatMessage(role: .user, content: trimmed))
            createPendingIDEEdit(editCommand)
            return
        }
        if selectedImages.isEmpty, handleLocalAIIDECommand(trimmed) {
            return
        }

        isRunning = true

        let messageText = trimmed.isEmpty && !selectedImages.isEmpty ? "Please describe these images." : trimmed
        let userMessageID = UUID().uuidString.lowercased()
        let userAttachments = selectedImages.enumerated().map { index, image in
            AIChatAttachment(
                id: "pending:\(userMessageID):\(index)",
                name: image.name,
                type: image.type,
                isPending: true,
                localURL: image.url
            )
        }
        let userMessage = AIChatMessage(id: userMessageID, role: .user, content: messageText, attachments: userAttachments)
        aiMessages.append(userMessage)
        if !selectedImages.isEmpty { aiPromptImages.removeAll { selected in selectedImages.contains(where: { $0.id == selected.id }) } }
        let bestClient = aiClients.readyForRuntime.first

        guard let bestClient else {
            if !selectedImages.isEmpty {
                isRunning = false
                aiMessages.removeAll(where: { $0.id == userMessage.id })
                aiSummary = "No live model is connected. Your images remain selected; connect a model and try again."
                return
            }
            let run = beginVisibleAIRun(
                prompt: trimmed,
                prefix: "desktop-http",
                title: "Finding model",
                detail: "No live websocket model is selected yet. Using the authenticated Hanasand AI endpoint so progress is still visible."
            )
            chatJobs[run.assistantMessage.id] = Task { [weak self] in
                guard let self else { return }
                defer { self.chatJobs[run.assistantMessage.id] = nil }
                await self.persistAIWorkspacePrompt(conversationID: run.conversationID, title: trimmed,
                                                    userMessage: userMessage, assistantMessage: run.assistantMessage)
                guard !Task.isCancelled, self.pendingChatReply?.id == run.assistantMessage.id else { return }
                await self.sendFallbackAIChat(trimmed)
                guard !Task.isCancelled, self.selectedAIWorkspaceConversationID == run.conversationID else { return }
                self.isRunning = false
                self.runNextQueuedPrompt()
            }
            return
        }

        guard let socket = aiSocketTask, aiSocketConnected else {
            if !selectedImages.isEmpty {
                isRunning = false
                aiPromptImages = selectedImages
                aiMessages.removeAll(where: { $0.id == userMessage.id })
                aiSummary = "The live model connection is unavailable. Your images are still attached."
                return
            }
            let run = beginVisibleAIRun(
                prompt: trimmed,
                prefix: "desktop-http",
                title: "Connecting",
                detail: "The websocket is not ready. Falling back to the authenticated Hanasand AI endpoint and showing progress here."
            )
            chatJobs[run.assistantMessage.id] = Task { [weak self] in
                guard let self else { return }
                defer { self.chatJobs[run.assistantMessage.id] = nil }
                await self.persistAIWorkspacePrompt(conversationID: run.conversationID, title: trimmed,
                                                    userMessage: userMessage, assistantMessage: run.assistantMessage)
                guard !Task.isCancelled, self.pendingChatReply?.id == run.assistantMessage.id else { return }
                await self.sendFallbackAIChat(trimmed)
                guard !Task.isCancelled, self.selectedAIWorkspaceConversationID == run.conversationID else { return }
                self.isRunning = false
                self.runNextQueuedPrompt()
            }
            return
        }

        let conversationId = selectedAIWorkspaceConversationID ?? UUID().uuidString.lowercased()
        selectedAIWorkspaceConversationID = conversationId
        let assistantMessageID = UUID().uuidString.lowercased()
        aiActiveConversationID = conversationId
        aiRunStartedAt = Date()
        aiLastDuration = "Running"
        aiTrace.removeAll()
        seedVisibleAIWork(for: trimmed)

        let assistantMessage = AIChatMessage(id: assistantMessageID, role: .assistant, content: "", isPending: true)
        ensureActiveAIResponse(conversationId: conversationId, assistantMessageId: assistantMessageID)

        chatJobs[assistantMessageID] = Task { [weak self] in
            guard let self else { return }
            defer { self.chatJobs[assistantMessageID] = nil }
            await self.persistAIWorkspacePrompt(
                conversationID: conversationId,
                title: trimmed,
                userMessage: userMessage,
                assistantMessage: assistantMessage
            )
            var uploadedDraftIDs = Set<String>()
            do {
                try Task.checkCancellation()
                var uploadedByIndex = Array<AIChatAttachment?>(repeating: nil, count: selectedImages.count)
                var imageDataByIndex = Array<Data?>(repeating: nil, count: selectedImages.count)
                if !selectedImages.isEmpty {
                    await self.sendAIImageSlotNotice(conversationID: conversationId, messageID: userMessage.id, count: selectedImages.count)
                    var nextPreparation = 0
                    try await withThrowingTaskGroup(of: PreparedAIChatImage.self) { group in
                        for _ in 0..<min(3, selectedImages.count) {
                            let index = nextPreparation
                            let image = selectedImages[index]
                            nextPreparation += 1
                            group.addTask {
                                try await self.prepareAIChatImage(image, index: index, conversationID: conversationId,
                                                                 messageID: userMessage.id)
                            }
                        }
                        while let prepared = try await group.next() {
                            guard prepared.data.count <= 20 * 1024 * 1024 else { throw NativePublicMediaImportError.tooLarge }
                            imageDataByIndex[prepared.index] = prepared.data
                            self.recordAIImagePreparation(prepared.preparationMilliseconds)
                            if nextPreparation < selectedImages.count {
                                let index = nextPreparation
                                let nextImage = selectedImages[index]
                                nextPreparation += 1
                                group.addTask {
                                    try await self.prepareAIChatImage(nextImage, index: index, conversationID: conversationId,
                                                                     messageID: userMessage.id)
                                }
                            }
                        }
                    }
                    let totalImageBytes = imageDataByIndex.compactMap { $0 }.reduce(0) { $0 + $1.count }
                    guard totalImageBytes <= 20 * 1024 * 1024 else { throw NativePublicMediaImportError.tooLarge }

                    var nextUpload = 0
                    try await withThrowingTaskGroup(of: UploadedAIChatImage.self) { group in
                        for _ in 0..<min(3, selectedImages.count) {
                            let index = nextUpload
                            let image = selectedImages[index]
                            guard let data = imageDataByIndex[index] else { throw NativePublicMediaImportError.invalidResponse }
                            nextUpload += 1
                            group.addTask {
                                try await self.uploadAIChatImage(data: data, image: image, index: index)
                            }
                        }
                        while let result = try await group.next() {
                            uploadedByIndex[result.index] = result.attachment
                            uploadedDraftIDs.insert(selectedImages[result.index].id)
                            if let messageIndex = self.aiMessages.firstIndex(where: { $0.id == userMessage.id }) {
                                self.aiMessages[messageIndex].attachments[result.index] = result.attachment
                                self.queueAIWorkspaceMessagePersistence(self.aiMessages[messageIndex], conversationID: conversationId)
                            }
                            await self.sendAIImageReadyNotice(conversationID: conversationId, messageID: userMessage.id,
                                                              index: result.index, attachment: result.attachment)
                            if nextUpload < selectedImages.count {
                                let index = nextUpload
                                let image = selectedImages[index]
                                guard let data = imageDataByIndex[index] else { throw NativePublicMediaImportError.invalidResponse }
                                nextUpload += 1
                                group.addTask {
                                    try await self.uploadAIChatImage(data: data, image: image, index: index)
                                }
                            }
                        }
                    }
                }
                let uploaded = uploadedByIndex.compactMap { $0 }
                let imageData = imageDataByIndex.compactMap { $0 }
                var requestMessages = self.aiRequestMessages()
                if !imageData.isEmpty, let last = requestMessages.indices.last {
                    var parts: [DesktopAIJSONValue] = [.object(["type": .string("text"), "text": .string(messageText)])]
                    parts += imageData.map { data in
                        .object(["type": .string("image_url"), "image_url": .object(["url": .string("data:image/jpeg;base64,\(data.base64EncodedString())")])])
                    }
                    requestMessages[last] = AIPromptRequest.Message(role: "user", content: .array(parts))
                }
                let request = AIPromptRequest(
                    type: "prompt_request",
                    conversationId: conversationId,
                    assistantMessageId: assistantMessageID,
                    userMessage: AIPromptRequest.UserMessage(
                        id: userMessage.id,
                        content: trimmed,
                        createdAt: ISO8601DateFormatter().string(from: userMessage.createdAt),
                        files: uploaded.map { .init(id: $0.id, name: $0.name, type: $0.type) }
                    ),
                    clientName: bestClient.name,
                    messages: requestMessages,
                    maxTokens: maxTokens,
                    temperature: temperature
                )
                let data = try JSONEncoder().encode(request)
                guard let text = String(data: data, encoding: .utf8) else {
                    throw HanasandAIError.invalidPayload
                }
                try Task.checkCancellation()
                guard self.pendingChatReply?.id == assistantMessageID else { return }
                self.chatSendSockets[assistantMessageID] = ObjectIdentifier(socket)
                self.lastChatActivity[assistantMessageID] = Date()
                do {
                    try await socket.send(.string(text))
                } catch {
                    guard !Task.isCancelled, self.pendingChatReply?.id == assistantMessageID else { return }
                    self.chatSendSockets[assistantMessageID] = nil
                    if self.aiSocketTask === socket { self.scheduleAISocketReconnect(reason: error.localizedDescription) }
                    // A failed write may have reached the gateway. Never replay a possible action.
                    self.failActiveAIResponse("The request was interrupted. Check the conversation before retrying.")
                }
            } catch {
                if !selectedImages.isEmpty, self.selectedAIWorkspaceConversationID == conversationId {
                    await self.sendAIImageSlotNotice(conversationID: conversationId, messageID: userMessage.id, count: 0)
                    self.aiPromptImages.insert(contentsOf: selectedImages.filter { !uploadedDraftIDs.contains($0.id) }, at: 0)
                    if let index = self.aiMessages.firstIndex(where: { $0.id == userMessage.id }) {
                        self.aiMessages[index].attachments.removeAll(where: \.isPending)
                        self.queueAIWorkspaceMessagePersistence(self.aiMessages[index], conversationID: conversationId)
                    }
                }
                guard !Task.isCancelled, self.pendingChatReply?.id == assistantMessageID else { return }
                self.appendAITrace(.error, title: "Request", detail: error.localizedDescription)
                self.failActiveAIResponse(error.localizedDescription)
            }
        }
    }

    func beginVisibleAIRun(prompt: String, prefix: String, title: String, detail: String) -> (conversationID: String, assistantMessage: AIChatMessage) {
        let conversationId = selectedAIWorkspaceConversationID ?? UUID().uuidString.lowercased()
        selectedAIWorkspaceConversationID = conversationId
        aiActiveConversationID = conversationId
        aiRunStartedAt = Date()
        aiLastDuration = "Running"
        aiTrace.removeAll()
        seedVisibleAIWork(for: prompt)
        let assistantID = UUID().uuidString.lowercased()
        ensureActiveAIResponse(conversationId: conversationId, assistantMessageId: assistantID)
        return (conversationId, AIChatMessage(id: assistantID, role: .assistant, content: "", isPending: true))
    }

    func seedVisibleAIWork(for prompt: String) {
        let lower = prompt.lowercased()
        if lower.contains("nextjs") || lower.contains("next.js") {
            appendAITrace(
                .tool,
                title: "sandbox/ai-nextjs-app",
                detail: [
                    "Creating files in sandbox/ai-nextjs-app",
                    "Writing package.json, tsconfig.json, next.config.ts, src/app/layout.tsx, src/app/page.tsx, and src/app/globals.css",
                ].joined(separator: "\n")
            )
            return
        }
        if lower.contains("search") || lower.contains("find") {
            appendAITrace(.tool, title: "Searching workspace", detail: "Listing project files and locating the relevant code paths")
            return
        }
    }

    func handleLocalAIBrowserCommand(_ prompt: String) -> Bool {
        guard let command = BrowserChatCommand.parse(prompt) else { return false }

        switch command.kind {
        case .open:
            return false
        case .popOut:
            aiMessages.append(AIChatMessage(role: .user, content: prompt))
            let resolved = BrowserTargetResolver.resolve(command.target)
            popOutBrowser(url: resolved.url, title: resolved.title, minified: false, source: "AI chat")
            aiMessages.append(AIChatMessage(role: .assistant, content: "Popped out \(resolved.title) in the Hanasand floating browser."))
            appendAITrace(.tool, title: "Browser pop out", detail: "Opened \(resolved.url) in the existing floating browser.")
        case .popOutCurrent:
            aiMessages.append(AIChatMessage(role: .user, content: prompt))
            popOutBrowser(source: "AI chat")
            aiMessages.append(AIChatMessage(role: .assistant, content: "Popped out the current Workspace browser page."))
            appendAITrace(.tool, title: "Browser pop out", detail: "Opened \(browserActiveAddress) in the existing floating browser.")
        }
        return true
    }
}
