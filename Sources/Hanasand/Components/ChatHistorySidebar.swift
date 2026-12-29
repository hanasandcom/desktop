import SwiftUI

struct ChatHistorySidebar: View {
    @EnvironmentObject private var model: DesktopAgentModel
    var body: some View {
        ChatHistoryContent(model: model, state: ChatHistoryState(model)).equatable()
    }
}

// Arrays and sets share their storage until a history update. Unrelated model
// publications (including streaming progress) need not rebuild every menu.
struct ChatHistoryState: Equatable, Sendable {
    let conversations: [DesktopAIConversation]
    let selectedID: String?
    let saving: Set<String>
    let editError: String
    let loading: Bool
    let loadError: String

    @MainActor init(_ model: DesktopAgentModel) {
        conversations = model.aiWorkspaceConversations
        selectedID = model.selectedAIWorkspaceConversationID
        saving = model.savingChatIDs
        editError = model.chatEditError
        loading = model.isLoadingAIWorkspaceConversations
        loadError = model.aiWorkspaceConversationsError
    }

    func ordered(archived: Bool) -> [DesktopAIConversation] {
        var pinned: [DesktopAIConversation] = []
        var regular: [DesktopAIConversation] = []
        for chat in conversations where (chat.archivedAt != nil) == archived {
            if chat.isSidebarPinned { pinned.append(chat) }
            else { regular.append(chat) }
        }
        pinned.append(contentsOf: regular)
        return pinned
    }
}

private struct ChatHistoryContent: View, Equatable {
    let model: DesktopAgentModel
    let state: ChatHistoryState

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.model === rhs.model else { return false }
        return lhs.state == rhs.state
    }

    @Environment(\.desktopTheme) private var theme
    @Environment(\.locale) private var locale
    @State private var showingArchivedChats = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                showingArchivedChats = false
                model.startNewAIWorkspaceConversation()
            } label: {
                Label("New chat", systemImage: "square.and.pencil")
                    .font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(9)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.text)
            .help("Start a new chat")

            let chats = state.ordered(archived: showingArchivedChats)
            if showingArchivedChats || state.conversations.contains(where: { $0.archivedAt != nil }) {
                Picker("History", selection: $showingArchivedChats) {
                    Text("Chats").tag(false)
                    Text("Archived").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
            }
            if !state.editError.isEmpty {
                Text(state.editError).font(.caption).foregroundStyle(theme.danger)
            }
            if chats.isEmpty {
                if state.loading {
                    ProgressView("Loading chats…")
                } else {
                    Text(state.loadError.isEmpty
                         ? locale.desktopText(showingArchivedChats ? "No archived chats." : "Your previous chats will appear here.")
                         : state.loadError)
                        .font(.system(size: 12)).foregroundStyle(theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true).padding(.vertical, 12)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(chats) { conversation in
                            ChatHistoryRow(model: model, chat: conversation,
                                           selected: state.selectedID == conversation.id,
                                           saving: state.saving.contains(conversation.id))
                                .equatable()
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
