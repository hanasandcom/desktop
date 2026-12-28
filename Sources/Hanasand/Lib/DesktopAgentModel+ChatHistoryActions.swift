import Foundation

extension DesktopAIConversation {
    var isSidebarPinned: Bool {
        if case .string(let value) = workspaceMeta["sidebarPinnedAt"] { return !value.isEmpty }
        return false
    }
}

enum ChatHistoryEdit {
    case rename(String), togglePin, toggleArchive
}

extension DesktopAgentModel {
    func prepareVisualChatHistoryFixture(scrolled: Bool = false) {
        guard isVisualFixture else { return }
        settings.authToken = "visual-review-only"
        settings.userID = "visual-review"
        // Distinct titles make a six-row scroll observable even at exact row boundaries.
        let titles = [
            "List my VMs",
            "VM inventory question",
            "Voice call",
            "Search my mail",
            "Untitled project",
            "Summarize notes",
            "Check disk usage",
            "Review deployment logs",
            "Gallery imports",
            "Network status",
            "Build desktop app",
            "Read support ticket",
            "Show recent files",
            "Release checklist",
            "Compare CPU usage",
            "Storage report",
            "Find a document",
            "Backup schedule",
            "Service alerts",
            "Prepare a draft",
            "Show running VMs",
            "Open calendar",
            "Meeting notes",
            "List repositories",
            "Review account settings",
            "Start a project",
            "Check DNS records",
            "Server locations",
            "Explain this chart",
            "Monthly report",
        ]
        aiWorkspaceConversations = titles.enumerated().map { index, title in
            let createdAt = ISO8601DateFormatter().string(
                from: Date(timeIntervalSince1970: 1_792_728_000 - Double(index * 60))
            )
            var conversation = DesktopAIConversation(
                id: "visual-review-history-\(index)",
                ownerId: "visual-review",
                title: title,
                createdAt: createdAt
            )
            conversation.messages = [DesktopAIMessage(
                id: "visual-review-reply-\(index)",
                role: "assistant",
                content: index.isMultiple(of: 2)
                    ? "Here is the result from the local review fixture."
                    : "I checked the VM inventory and found the matching entries.",
                createdAt: createdAt
            )]
            if index == 0 {
                conversation.workspaceMeta["sidebarPinnedAt"] = .string(createdAt)
            }
            return conversation
        }
        visualFixtureScrolledChatHistory = scrolled
    }

    func applyChatHistoryUpdate(_ event: AISocketEvent) {
        guard let id = event.conversationId, let title = event.title, let stamp = event.updatedAt,
              let pinned = event.pinned, let archived = event.archived,
              pinned == (event.sidebarPinnedAt != nil), archived == (event.archivedAt != nil),
              let index = aiWorkspaceConversations.firstIndex(where: { $0.id == id }) else { return }
        var chat = aiWorkspaceConversations[index]
        chat.title = title
        chat.archivedAt = event.archivedAt
        chat.workspaceMeta["sidebarPinnedAt"] = event.sidebarPinnedAt.map(DesktopAIJSONValue.string)
        chat.updatedAt = stamp
        replaceChatMetadata(chat)
    }

    private func replaceChatMetadata(_ chat: DesktopAIConversation) {
        guard let index = aiWorkspaceConversations.firstIndex(where: { $0.id == chat.id }) else { return }
        // A concurrent workspace fetch may have started before this edit.
        if isLoadingAIWorkspaceConversations {
            aiWorkspaceConversationLoadID = UUID()
            isLoadingAIWorkspaceConversations = false
        }
        var current = aiWorkspaceConversations[index]
        current.title = chat.title
        current.archivedAt = chat.archivedAt
        current.workspaceMeta["sidebarPinnedAt"] = chat.workspaceMeta["sidebarPinnedAt"]
        current.updatedAt = chat.updatedAt
        aiWorkspaceConversations[index] = current
    }

    func editChat(_ id: String, _ edit: ChatHistoryEdit) {
        guard let original = aiWorkspaceConversations.first(where: { $0.id == id }),
              original.canWrite, !savingChatIDs.contains(id) else { return }
        let fields: [String: DesktopAIJSONValue]
        var next = original
        let now = ISO8601DateFormatter().string(from: Date())
        switch edit {
        case .rename(let draft):
            let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, title != original.title else { return }
            next.title = title
            fields = ["title": .string(title)]
        case .toggleArchive:
            next.archivedAt = original.archivedAt == nil ? now : nil
            fields = ["archivedAt": next.archivedAt.map(DesktopAIJSONValue.string) ?? .null]
        case .togglePin:
            next.workspaceMeta["sidebarPinnedAt"] = original.isSidebarPinned ? .null : .string(now)
            fields = ["workspaceMeta": .object(next.workspaceMeta)]
        }
        let account = settings.userID
        savingChatIDs.insert(id)
        chatEditError = ""
        replaceChatMetadata(next)
        Task {
            defer { savingChatIDs.remove(id) }
            do {
                let client = try DesktopAIWorkspaceClient(settings: settings)
                let saved = try await client.patchChat(id: id, fields: fields)
                guard account == settings.userID, saved.id == id,
                      aiWorkspaceConversations.first(where: { $0.id == id })?.updatedAt == original.updatedAt else { return }
                replaceChatMetadata(saved)
            } catch {
                guard account == settings.userID else { return }
                if aiWorkspaceConversations.first(where: { $0.id == id })?.updatedAt == original.updatedAt {
                    replaceChatMetadata(original)
                }
                chatEditError = "Could not save the chat change. " + error.localizedDescription
            }
        }
    }
}
