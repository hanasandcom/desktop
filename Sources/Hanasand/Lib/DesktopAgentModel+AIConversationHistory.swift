import Foundation

extension DesktopAgentModel {
    func loadAIConversationHistory() async {
        let loadID = UUID()
        aiWorkspaceConversationLoadID = loadID
        isLoadingAIWorkspaceConversations = true
        aiWorkspaceConversationsError = ""
        defer {
            if aiWorkspaceConversationLoadID == loadID {
                isLoadingAIWorkspaceConversations = false
            }
        }

        do {
            let client = try DesktopAIWorkspaceClient(settings: settings)
            let workspace = try await client.loadWorkspace()
            guard aiWorkspaceConversationLoadID == loadID else { return }
            aiWorkspaceConversations = workspace.conversations
                .filter { $0.archivedAt == nil }
                .sorted { $0.updatedAt > $1.updatedAt }
            if let selectedAIWorkspaceConversationID,
               !aiWorkspaceConversations.contains(where: { $0.id == selectedAIWorkspaceConversationID }) {
                self.selectedAIWorkspaceConversationID = nil
            }
        } catch {
            guard aiWorkspaceConversationLoadID == loadID else { return }
            aiWorkspaceConversationsError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func selectAIWorkspaceConversation(_ conversation: DesktopAIConversation) {
        selectedAIWorkspaceConversationID = conversation.id
        aiMessages = conversation.messages.compactMap { message in
            guard !message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let role: AIChatMessage.Role = message.role == "user" ? .user : .assistant
            return AIChatMessage(
                id: message.id,
                role: role,
                content: message.content,
                createdAt: Self.aiConversationDate(message.createdAt),
                isPending: message.pending,
                isError: message.error
            )
        }
        aiTrace = []
        pendingIDEEdit = nil
    }

    func startNewAIWorkspaceConversation() {
        selectedAIWorkspaceConversationID = nil
        aiMessages = []
        aiTrace = []
        pendingIDEEdit = nil
        prompt = ""
    }

    var selectedAIWorkspaceConversationTitle: String? {
        guard let selectedAIWorkspaceConversationID else { return nil }
        return aiWorkspaceConversations.first(where: { $0.id == selectedAIWorkspaceConversationID })?.title
    }

    private static func aiConversationDate(_ value: String) -> Date {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? Date()
    }
}
