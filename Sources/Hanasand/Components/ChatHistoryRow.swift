import SwiftUI

struct ChatHistoryRow: View, Equatable {
    let model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    let chat: DesktopAIConversation
    let selected: Bool
    let saving: Bool

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.model === rhs.model, lhs.selected == rhs.selected,
              lhs.saving == rhs.saving else { return false }
        return lhs.chat == rhs.chat
    }
    @State private var hovered = false
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 5) {
            if editing {
                TextField("Chat name", text: $draft)
                    .focused($focused)
                    .onSubmit(save)
                    .onExitCommand { editing = false }
                    .onAppear { focused = true }
                Button(action: save) { Image(systemName: "checkmark") }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Save name")
                Button { editing = false } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("Cancel rename")
            } else {
                Button(action: { model.selectAIWorkspaceConversation(chat) }) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            if chat.isSidebarPinned { Image(systemName: "pin.fill").font(.caption2) }
                            (chat.title.isEmpty ? Text("New chat") : Text(verbatim: chat.title))
                                .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        }.foregroundStyle(theme.text)
                        if let preview = chat.messages.last(where: { !$0.content.isEmpty })?.content {
                            Text(verbatim: preview).font(.system(size: 11))
                                .foregroundStyle(theme.textTertiary).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                if saving {
                    ProgressView().controlSize(.small)
                } else if chat.canWrite {
                    Menu { actions } label: {
                        Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .opacity(hovered ? 1 : 0)
                    .accessibilityLabel("Chat actions")
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 9).padding(.vertical, 8)
        .background(hovered || selected ? theme.card : .clear,
                    in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .contextMenu {
            if !editing && chat.canWrite && !saving { actions }
        }
    }

    @ViewBuilder private var actions: some View {
        Button {
            draft = chat.title
            editing = true
        } label: { Label("Rename", systemImage: "pencil") }
        Button { model.editChat(chat.id, .togglePin) } label: {
            Label(chat.isSidebarPinned ? "Unpin" : "Pin", systemImage: chat.isSidebarPinned ? "pin.slash" : "pin")
        }
        Button { model.editChat(chat.id, .toggleArchive) } label: {
            Label(chat.archivedAt == nil ? "Archive" : "Unarchive", systemImage: "archivebox")
        }
    }

    private func save() {
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.editChat(chat.id, .rename(draft))
        editing = false
    }
}
