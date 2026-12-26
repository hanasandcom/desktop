import SwiftUI

extension MailNativePanel {
    var accountSetupPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Account", value: overview?.mailboxAddress ?? model.selectedMailAccountUser)
            LabeledContent("IMAP", value: mailServerLine(kind: "imap"))
            LabeledContent("SMTP", value: mailServerLine(kind: "smtp"))
            if let health = overview?.health {
                LabeledContent("Connection", value: health.status.capitalized)
                if let checked = health.checkedAt {
                    LabeledContent("Checked", value: formatDateText(checked, fallback: checked))
                }
                if let count = health.queueDepth { LabeledContent("Pending", value: String(count)) }
                if let ms = health.smtpBannerLatencyMs { LabeledContent("SMTP latency", value: "\(ms) ms") }
                ForEach(health.checks ?? []) { check in
                    LabeledContent(check.label ?? check.id, value: check.status?.capitalized ?? "Unknown")
                    if let detail = check.detail { Text(detail).font(.caption).foregroundStyle(theme.textSecondary) }
                }
            }
        }
        .textSelection(.enabled)
    }

    func mailServerLine(kind: String) -> String {
        guard let settings = overview?.settings else { return "Not configured" }
        if kind == "imap" {
            return "\(settings.imapHost ?? settings.host ?? "imap"):\(settings.imapPort ?? 0)"
        }
        return "\(settings.smtpHost ?? settings.host ?? "smtp"):\(settings.smtpPort ?? 0)"
    }

    func mailboxSidebar(_ overview: MailOverviewEnvelope) -> some View {
        List {
            Section {
                ForEach(overview.mailboxes) { mailbox in
                    mailboxButton(mailbox, selected: mailbox.id == (overview.selectedMailboxId ?? model.selectedMailboxID))
                }
            } header: {
                Text(overview.mailboxAddress ?? overview.mailboxUser ?? "Mailboxes").foregroundStyle(theme.text)
            }
            let accounts = (overview.accessibleAccounts ?? []).filter {
                $0.id.caseInsensitiveCompare(overview.mailboxUser ?? "") != .orderedSame
            }
            if !accounts.isEmpty {
                Section {
                    ForEach(accounts) { account in
                        Button {
                            showsMailboxNavigation = false
                            Task { await model.selectMailAccount(account) }
                        } label: {
                            VStack(alignment: .leading) {
                                if let name = account.name { Text(name) }
                                Text(account.address).font(.caption)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(account.address)
                        .accessibilityLabel(Text(account.address))
                        .disabled(model.mailSendIsInFlight)
                    }
                } header: {
                    Text("Shared mailboxes").foregroundStyle(theme.text)
                }
            }
        }
        .listStyle(.sidebar)
        .frame(width: 340, height: 460)
    }

    func mailboxButton(_ mailbox: MailOverviewEnvelope.Mailbox, selected: Bool) -> some View {
        Button {
            showsMailboxNavigation = false
            Task { await model.selectMailbox(mailbox) }
        } label: {
            HStack {
                Image(systemName: mailboxIcon(mailbox))
                    .foregroundStyle(theme.textSecondary)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(mailbox.displayName).lineLimit(1)
                Spacer()
                if let unread = mailbox.unreadEmails, unread > 0 {
                    Text("\(unread)").font(.caption.monospacedDigit())
                }
                if selected { Image(systemName: "checkmark") }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(mailbox.countLabel)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            if !model.selectedMailMessageIDs.isEmpty {
                Button("Move selected here") {
                    showsMailboxNavigation = false
                    Task { await model.moveSelectedMail(to: mailbox) }
                }
            }
        }
    }

    func mailboxIcon(_ mailbox: MailOverviewEnvelope.Mailbox) -> String {
        switch mailbox.role?.lowercased() {
        case "inbox": return "tray.full"
        case "archive": return "archivebox"
        case "trash": return "trash"
        case "junk": return "exclamationmark.octagon"
        case "sent": return "paperplane"
        case "drafts": return "doc.text"
        default: return mailbox.parentId == nil ? "folder" : "folder.fill"
        }
    }
}
