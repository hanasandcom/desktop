import SwiftUI

struct MailCommandTarget: Equatable {
    let user: String
    let mailboxUser: String
    let mailboxID: String
    let messageID: String

    @MainActor static func isActive(_ model: DesktopAgentModel) -> Bool {
        model.hasHanasandAuth && !model.routeSearchPresented && !model.mailComposerExpanded && !model.mailSendIsInFlight
            && (model.selectedSection == .mail || (model.selectedSection == .dashboard && model.selectedDashboardPath == "/mail"))
    }

    @MainActor init?(_ model: DesktopAgentModel) {
        guard Self.isActive(model), model.mailReaderVisible, model.selectedMailMessageIDs.isEmpty,
              let overview = model.mailOverview, let message = overview.selectedMessage,
              !message.id.isEmpty, model.selectedMailMessageID == message.id,
              let account = overview.mailboxUser, !account.isEmpty, account == model.selectedMailAccountUser,
              let folder = overview.selectedMailboxId, !folder.isEmpty, folder == model.selectedMailboxID else { return nil }
        user = model.effectiveUserIDForRequests
        if let actor = overview.permissions?.id, actor != user { return nil }
        mailboxUser = account
        mailboxID = folder
        messageID = message.id
    }
}

extension Hanasand {
    @CommandsBuilder var mailCommands: some Commands {
        let locale = model.selectedLanguage.locale
        let target = MailCommandTarget(model)
        let active = MailCommandTarget.isActive(model)
        let canSend = active && model.mailOverview?.canSend == true
        CommandMenu(locale.desktopText("Mail")) {
            Button(locale.desktopText("Open Mail")) {
                model.selectedSection = .mail
            }
            .keyboardShortcut("1", modifiers: [.command, .shift])
            .disabled(!model.hasHanasandAuth || model.routeSearchPresented)

            Button(locale.desktopText("Refresh Mail")) {
                Task { await model.loadMailOverview() }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(!active)

            Button(locale.desktopText("New Message")) {
                model.mailComposerExpanded = true
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(!canSend)

            if let target {
                Divider()
                let message = model.mailOverview?.selectedMessage
                mailAction("Mark Read/Unread", message?.isRead == true ? "unread" : "read", target)
                    .keyboardShortcut("u", modifiers: [.command, .shift])
                mailAction("Flag/Unflag", message?.isFlagged == true ? "unflag" : "flag", target)
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                mailAction("Archive", "archive", target)
                    .keyboardShortcut("e", modifiers: [.command, .shift])

                Group {
                    Button(locale.desktopText("Reply")) {
                        if target == MailCommandTarget(model) { model.composeReplyToSelectedMail() }
                    }
                    .keyboardShortcut("r", modifiers: .command)
                    Button(locale.desktopText("Reply All")) {
                        if target == MailCommandTarget(model) { model.composeReplyAllToSelectedMail() }
                    }
                    .keyboardShortcut("r", modifiers: [.command, .option, .shift])
                    Button(locale.desktopText("Forward")) {
                        if target == MailCommandTarget(model) { model.composeForwardSelectedMail() }
                    }
                    .keyboardShortcut("f", modifiers: [.command, .option])
                }
                .disabled(!canSend)

                mailAction("Move to Trash", "trash", target)
                    .keyboardShortcut(.delete, modifiers: [.command, .control])
            }
        }
    }

    private func mailAction(_ title: String, _ action: String, _ target: MailCommandTarget) -> some View {
        Button(model.selectedLanguage.locale.desktopText(title)) {
            Task { @MainActor in
                // The user may have navigated or changed accounts since the menu was built.
                guard target == MailCommandTarget(model), let message = model.mailOverview?.selectedMessage else { return }
                await model.runMailAction(action, message: message) {
                    if (action == "trash" || action == "archive") && target == MailCommandTarget(model) {
                        model.mailReaderVisible = false
                        model.selectedMailMessageID = ""
                    }
                }
            }
        }
    }
}
