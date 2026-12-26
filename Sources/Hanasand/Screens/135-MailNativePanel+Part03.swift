import SwiftUI

extension MailNativePanel {
    func threadedMessageList(_ overview: MailOverviewEnvelope) -> some View {
        let messages = filteredMessages
        let ids = messages.map(\.id)
        return VStack(alignment: .leading, spacing: 4) {
            if showSearch {
                TextField("Search mail", text: $searchText)
                    .focused($searchFocused)
                    .onAppear { searchFocused = true }
                    .onExitCommand { searchText = ""; showSearch = false }
            }
            if !model.selectedMailMessageIDs.isEmpty { selectionActions(overview) }
            if !model.mailSearchError.isEmpty {
                HStack {
                    Text(model.mailSearchError).font(.callout).foregroundStyle(theme.danger)
                    Button("Retry") { Task { await model.searchMail(searchText) } }
                }
            }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(messages) { message in
                            messageRow(message).id(message.id)
                            Divider()
                        }
                        if !messages.isEmpty { pagingControls(overview) }
                    }
                }
                .overlay {
                    if messages.isEmpty && model.mailSearchError.isEmpty {
                        if model.mailSearchPending {
                            ProgressView().controlSize(.small)
                        } else {
                            VStack(spacing: 8) {
                                Image(systemName: "tray").font(.title2).accessibilityHidden(true)
                                Text(searchText.isEmpty && quickFilter == .all ? "No messages" : "No matching mail")
                            }
                            .foregroundStyle(theme.textSecondary)
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    if messages.isEmpty { pagingControls(overview) }
                }
                .focusable()
                .focused($listFocused)
                .focusEffectDisabled()
                .disabled(showsMessageReader)
                .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                    guard !ids.isEmpty else { return .ignored }
                    let offset = press.key == .downArrow ? 1 : -1
                    let id = MailListNavigation.target(in: ids, current: keyboardMessageID, offset: offset)
                    keyboardMessageID = id
                    if let id { proxy.scrollTo(id) }
                    return .handled
                }
                .onKeyPress(.return) {
                    guard let message = messages.first(where: { $0.id == keyboardMessageID }) else { return .ignored }
                    openMessage(message)
                    return .handled
                }
                .onKeyPress("a", phases: .down) { press in
                    guard press.modifiers == .command else { return .ignored }
                    model.selectAllVisibleMailMessages(messages)
                    return .handled
                }
                .onKeyPress(.space) {
                    guard let message = messages.first(where: { $0.id == keyboardMessageID }) else { return .ignored }
                    model.toggleMailSelection(message)
                    return .handled
                }
                .onChange(of: showsMessageReader) { _, reading in
                    if !reading { listFocused = true }
                }
                .onChange(of: ids, initial: true) { _, visible in
                    if let keyboardMessageID, !visible.contains(keyboardMessageID) { self.keyboardMessageID = nil }
                    let selection = model.selectedMailMessageIDs.intersection(visible)
                    if selection != model.selectedMailMessageIDs { model.selectedMailMessageIDs = selection }
                }
            }
        }
    }

    @ViewBuilder
    private func pagingControls(_ overview: MailOverviewEnvelope) -> some View {
        if let cursor = model.mailSearchCursor, !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Button("Load more results") { Task { await model.searchMail(searchText, after: cursor) } }
                .disabled(model.mailSearchPending)
                .padding(8)
        } else if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, overview.nextCursor != nil {
            let mailboxID = overview.selectedMailboxId ?? model.selectedMailboxID
            let scope = "\(overview.mailboxUser ?? model.userIDForRequests)|\(mailboxID)"
            Button("Load older messages") { Task { await model.loadMoreMailOverview() } }
                .disabled(MailInboxPaginationState.shared.isLoading(scope: scope))
                .padding(8)
        }
    }

    private func selectionActions(_ overview: MailOverviewEnvelope) -> some View {
        HStack(spacing: 6) {
            mailIcon("Select all", "checkmark.circle") { model.selectAllVisibleMailMessages(filteredMessages) }
            mailIcon("Clear selection", "xmark.circle") { model.clearMailSelection() }
            Spacer(minLength: 0)
            mailIcon("Archive", "archivebox") { Task { await model.runBulkMailAction("archive") } }
            mailIcon("Mark read", "envelope.open") { Task { await model.runBulkMailAction("read") } }
            mailIcon("Mark unread", "envelope.badge") { Task { await model.runBulkMailAction("unread") } }
            Menu {
                ForEach(overview.mailboxes) { mailbox in
                    Button(mailbox.displayName) { Task { await model.moveSelectedMail(to: mailbox) } }
                }
            } label: { Label("Move selected", systemImage: "folder") }
            .labelStyle(.iconOnly).menuStyle(.borderlessButton).fixedSize().help("Move selected")
            mailIcon("Move to trash", "trash") { Task { await model.runBulkMailAction("trash") } }
        }
    }

    private func openMessage(_ message: MailOverviewEnvelope.Message) {
        keyboardMessageID = message.id
        showsMessageReader = true
        Task { await model.selectMailMessage(message) }
    }

    func messageRow(_ message: MailOverviewEnvelope.Message) -> some View {
        let checked = model.selectedMailMessageIDs.contains(message.id)
        let unread = message.isRead != true
        return HStack(spacing: 6) {
            mailIcon(checked ? "Deselect message" : "Select message", checked ? "checkmark.square.fill" : "square") {
                keyboardMessageID = message.id
                listFocused = true
                model.toggleMailSelection(message)
            }
            .foregroundStyle(checked ? theme.accent : theme.textTertiary)
            Button { openMessage(message) } label: {
                HStack(alignment: .top, spacing: 7) {
                    Circle().fill(unread ? theme.accent : Color.clear).frame(width: 7, height: 7).padding(.top, 5)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(message.fromLabel).fontWeight(unread ? .bold : .medium)
                            if message.hasAttachment == true || !(message.attachments ?? []).isEmpty {
                                Image(systemName: "paperclip").accessibilityLabel("Attachments")
                            }
                            if message.isFlagged == true {
                                Image(systemName: "star.fill").foregroundStyle(theme.accent).accessibilityLabel("Starred")
                            }
                            Spacer(minLength: 2)
                            Text(message.dateLabel).font(.caption).foregroundStyle(theme.textSecondary).layoutPriority(1)
                        }
                        Text(message.subjectLabel).fontWeight(unread ? .semibold : .regular)
                        if let preview = message.preview, !preview.isEmpty {
                            Text(preview).font(.callout).foregroundStyle(theme.textSecondary)
                        }
                    }
                    .lineLimit(1)
                }
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(unread ? "Unread" : "Read")
        }
        .padding(.horizontal, 4)
        .background(checked || (listFocused && keyboardMessageID == message.id) ? theme.accentSoft : Color.clear)
        .contextMenu {
            Button(LocalizedStringKey(message.isRead == true ? "Mark unread" : "Mark read")) {
                Task { await model.runMailAction(message.isRead == true ? "unread" : "read", message: message) }
            }
            Button(LocalizedStringKey(message.isFlagged == true ? "Unflag" : "Flag")) {
                Task { await model.runMailAction(message.isFlagged == true ? "unflag" : "flag", message: message) }
            }
            Button("Archive") {
                Task { await model.runMailAction("archive", message: message) }
            }
            Button(LocalizedStringKey(message.isJunk == true ? "Not spam" : "Spam")) {
                Task { await model.runMailAction(message.isJunk == true ? "ham" : "junk", message: message) }
            }
            if message.isDeleted == true {
                Button("Restore") {
                    Task { await model.runMailAction("restore", message: message) }
                }
            }
            Button("Move to trash") {
                Task { await model.runMailAction("trash", message: message) }
            }
        }
    }
}

enum MailListNavigation {
    static func target(in ids: [String], current: String?, offset: Int) -> String? {
        guard let current, let index = ids.firstIndex(of: current) else {
            return offset < 0 ? ids.last : ids.first
        }
        return ids[min(max(index + offset, 0), ids.count - 1)]
    }
}
