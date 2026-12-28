import SwiftUI

struct ChatHistorySidebar: View {
    @EnvironmentObject private var model: DesktopAgentModel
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

            let chats = model.aiWorkspaceConversations.filter { ($0.archivedAt != nil) == showingArchivedChats }
            if showingArchivedChats || model.aiWorkspaceConversations.contains(where: { $0.archivedAt != nil }) {
                Picker("History", selection: $showingArchivedChats) {
                    Text("Chats").tag(false)
                    Text("Archived").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
            }
            if !model.chatEditError.isEmpty {
                Text(model.chatEditError).font(.caption).foregroundStyle(theme.danger)
            }
            if chats.isEmpty {
                if model.isLoadingAIWorkspaceConversations {
                    ProgressView("Loading chats…")
                } else {
                    Text(model.aiWorkspaceConversationsError.isEmpty
                         ? locale.desktopText(showingArchivedChats ? "No archived chats." : "Your previous chats will appear here.")
                         : model.aiWorkspaceConversationsError)
                        .font(.system(size: 12)).foregroundStyle(theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true).padding(.vertical, 12)
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(chats.filter(\.isSidebarPinned) + chats.filter { !$0.isSidebarPinned }) { conversation in
                                ChatHistoryRow(chat: conversation) {
                                    model.selectAIWorkspaceConversation(conversation)
                                }
                                .id(conversation.id)
                            }
                        }
                    }
                    .onAppear {
                        guard model.visualFixtureScrolledChatHistory else { return }
                        DispatchQueue.main.async {
                            proxy.scrollTo("visual-review-history-6", anchor: .top)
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
