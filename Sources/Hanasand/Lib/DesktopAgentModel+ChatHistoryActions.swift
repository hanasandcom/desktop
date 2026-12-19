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
