import Foundation

extension DesktopAgentModel {
    var pendingChatReply: AIChatMessage? {
        aiMessages.last { $0.role == .assistant && $0.isPending && !$0.isReconnectNotice }
    }

    func checkChatSocket() {
        guard !isVisualFixture else { return }
        guard let socket = aiSocketTask else { connectAISocket(); return }
        guard socket.state == .running else { reconnectChat(); return }
        guard aiSocketConnected, chatPingID == nil else { return }
        let probe = UUID()
        chatPingID = probe
        socket.sendPing { [weak self] error in
            Task { @MainActor in
                guard let self, self.chatPingID == probe else { return }
                self.chatPingID = nil
                guard self.aiSocketTask === socket else { return }
                if error != nil { self.reconnectChat() }
            }
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self, self.chatPingID == probe else { return }
            self.chatPingID = nil
            if self.aiSocketTask === socket { self.reconnectChat() }
        }
    }

    private func reconnectChat() {
        guard !isVisualFixture else { return }
        disconnectAISocket()
        connectAISocket()
    }

    func stopChatReply() {
        guard let reply = pendingChatReply else { return }
        interruptChatReply(reply, manual: true)
    }

    func interruptChatReply(_ reply: AIChatMessage, manual: Bool) {
        guard let index = aiMessages.firstIndex(where: { $0.id == reply.id && $0.isPending }) else { return }
        let job = chatJobs[reply.id]
        job?.cancel()
        let owner = chatSendSockets.removeValue(forKey: reply.id)
        lastChatActivity[reply.id] = nil
        interruptedReplies.append(reply.id)
        if interruptedReplies.count > 128 { interruptedReplies.removeFirst() }
        aiMessages[index].isPending = false
        aiMessages[index].toolProgressLabel = nil
        if aiMessages[index].content.isEmpty {
            aiMessages[index].content = selectedLanguage.locale.desktopText("Stopped")
        }
        let stopped = aiMessages[index]
        aiMessages.removeAll { $0.isReconnectNotice && $0.isPending }
        isRunning = pendingChatReply != nil
        aiActiveConversationID = isRunning ? selectedAIWorkspaceConversationID : nil
        aiRunStartedAt = nil
        // Closing the requester socket revokes its gateway tickets. Don't close a shared
        // socket while a different local conversation still has a request on it.
        if let socket = aiSocketTask, !chatSendSockets.values.contains(ObjectIdentifier(socket)),
           owner == ObjectIdentifier(socket) || !manual {
            reconnectChat()
        }
        guard manual, !isVisualFixture, let conversation = selectedAIWorkspaceConversationID else { return }
        let ownerID = settings.userID
        let previous = aiWorkspacePersistenceTask
        aiWorkspacePersistenceTask = Task { [weak self] in
            await previous?.value
            await job?.value
            guard !Task.isCancelled, self?.settings.userID == ownerID else { return }
            await self?.persistAIWorkspaceMessage(stopped, conversationID: conversation)
        }
    }

    func reconcileChatReply(_ conversation: DesktopAIConversation?, now: Date = Date()) {
        guard let reply = pendingChatReply,
              conversation == nil || conversation?.id == selectedAIWorkspaceConversationID else { return }
        if chatJobs[reply.id] != nil {
            if now.timeIntervalSince(reply.createdAt) >= 720 { interruptChatReply(reply, manual: false) }
            return
        }
        if let conversation, conversation.messages.contains(where: {
            $0.id == reply.id && $0.role == "assistant" && !$0.pending
        }) {
            chatSendSockets[reply.id] = nil
            lastChatActivity[reply.id] = nil
            selectAIWorkspaceConversation(conversation)
            return
        }
        let quiet = now.timeIntervalSince(lastChatActivity[reply.id] ?? reply.createdAt)
        // The broker expires websocket requests after 12 minutes. For younger turns
        // require a fresh saved pending row and sustained inactivity from all workers.
        let idle = aiSocketConnected && !aiClients.isEmpty && aiClients.allSatisfy {
            $0.model?.status == "idle" || $0.model?.status == "error"
        }
        let pending = conversation?.messages.contains { $0.id == reply.id && $0.pending } == true
        if quiet >= 720 || (quiet >= 90 && pending && idle) {
            interruptChatReply(reply, manual: false)
        }
    }
}
