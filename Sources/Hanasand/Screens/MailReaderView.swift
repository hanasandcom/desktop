import AppKit
import SwiftUI

struct MailReaderView<Content: View, Reactions: View, Attachments: View>: View {
    @Environment(\.locale) private var locale
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    let message: MailOverviewEnvelope.Message
    let overview: MailOverviewEnvelope
    @ViewBuilder let content: (Bool, Bool) -> Content
    @ViewBuilder let reactions: () -> Reactions
    @ViewBuilder let attachments: () -> Attachments

    @State private var expanded = false
    @State private var light = false
    @State private var autoFit = true
    @State private var showSecurity = false
    @State private var reactionAnchor = ""
    @State private var label = ""
    @State private var labeling = false
    @State private var confirmation = ""
    @State private var notice = ""
    @State private var addingReminder = false

    private var forward: String {
        switch model.selectedLanguage {
        case .norwegian: "Videresend"
        case .spanish: "Reenviar"
        case .english: "Forward"
        }
    }

    private var folder: String? {
        let ids = message.mailboxIds ?? []
        if let selected = overview.selectedMailboxId, ids.contains(selected) { return selected }
        return ids.first ?? overview.selectedMailboxId
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            toolbar
            if !notice.isEmpty { Text(LocalizedStringKey(notice)).foregroundStyle(theme.textSecondary) }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(message.subjectLabel).font(.title2.bold()).textSelection(.enabled)
                        if let box = overview.mailboxes.first(where: { $0.id == folder }) {
                            Text(box.displayName).font(.caption).padding(6).background(theme.cardRaised, in: Capsule())
                        }
                        Spacer()
                        Button { action(message.isFlagged == true ? "unflag" : "flag") } label: {
                            Image(systemName: message.isFlagged == true ? "star.fill" : "star")
                        }.help("Star message")
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        sender
                        MailTranslationBanner(messageID: message.id, mailboxUser: overview.mailboxUser ?? "")
                        content(light, autoFit)
                        attachments()
                    }.padding(14).background(theme.card, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            HStack(spacing: 12) {
                ActionButton(title: "Reply", icon: "arrowshape.turn.up.left") { model.composeReplyToSelectedMail() }
                ActionButton(title: forward, icon: "arrowshape.turn.up.right") { model.composeForwardSelectedMail() }
                reactionButton("bottom")
            }
        }
        .foregroundStyle(theme.text)
        .sheet(isPresented: $showSecurity) {
            VStack(alignment: .leading, spacing: 14) {
                Label("Message security", systemImage: "lock.shield").font(.headline)
                Text("The mail server did not provide encryption details for this message. Remote images are blocked until you choose to load them.")
                Button("Done") { showSecurity = false }.keyboardShortcut(.defaultAction)
            }.padding(24).frame(width: 400).background(theme.card).foregroundStyle(theme.text)
        }
        .alert("Move to label", isPresented: $labeling) {
            TextField("Label name", text: $label)
            Button("Cancel", role: .cancel) {}
            Button("Move") { action("label", labelName: label) }
                .disabled(label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || label.count > 64)
        }
        .confirmationDialog("Confirm mail action", isPresented: Binding(
            get: { !confirmation.isEmpty }, set: { if !$0 { confirmation = "" } }
        ), presenting: confirmation) { value in
            Button(value == "ignore" ? "Block sender and move to spam" : "Report illegal content", role: .destructive) {
                action(value)
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var toolbar: some View {
        HStack(spacing: 16) {
            Button { model.mailReaderVisible = false } label: { Label("Back", systemImage: "arrow.left") }
            Spacer()
            Button { action("archive") } label: { Label("Archive", systemImage: "archivebox") }
            Button { action("trash") } label: { Label("Trash", systemImage: "trash") }
            Button { action(message.isRead == true ? "unread" : "read") } label: {
                Label(LocalizedStringKey(message.isRead == true ? "Mark unread" : "Mark read"),
                      systemImage: message.isRead == true ? "envelope.badge" : "envelope.open")
            }
            Menu {
                Menu("Move") {
                    ForEach(overview.mailboxes) { box in
                        Button(box.displayName) { action("move", destination: box.id) }
                    }
                }
                Button("Label…") { labeling = true }
                Button("Mark unimportant") { action("unimportant") }
                Menu("Snooze") {
                    Button("One hour") { action("snooze", delay: 3600) }
                    Button("One day") { action("snooze", delay: 86400) }
                    Button("One week") { action("snooze", delay: 604800) }
                }.disabled(folder == nil)
                Button("Add to reminders") { addReminder() }.disabled(addingReminder)
                Button("Ignore sender…") { confirmation = "ignore" }
                Divider()
                Toggle("Light theme", isOn: $light)
                Button(LocalizedStringKey(autoFit ? "Undo auto-fit" : "Auto-fit")) { autoFit.toggle() }.disabled(!message.hasHTMLBody)
                Button("Print…") { printMail() }
                if message.isDeleted == true { Button("Restore") { action("restore") } }
                spam
                Button("Report illegal content…") { confirmation = "report-illegal" }
            } label: { Label("More", systemImage: "ellipsis") }
            .menuIndicator(.hidden).fixedSize()
        }.labelStyle(.iconOnly).buttonStyle(.borderless).font(.title3)
    }

    private var spam: some View {
        Button(LocalizedStringKey(message.isJunk == true ? "Not spam" : "Report spam")) { action(message.isJunk == true ? "ham" : "junk") }
    }

    private var sender: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(message.fromLabel).font(.headline).textSelection(.enabled)
                Text(message.dateLabel).font(.caption).foregroundStyle(theme.textSecondary)
                Spacer()
                reactionButton("header")
                Button { model.composeForwardSelectedMail() } label: {
                    Label(forward, systemImage: "arrowshape.turn.up.right").labelStyle(.iconOnly)
                }
                Menu {
                    Button("Reply") { model.composeReplyToSelectedMail() }
                    Button("Reply all") { model.composeReplyAllToSelectedMail() }
                    Button(forward) { model.composeForwardSelectedMail() }
                    Button("Print…") { printMail() }
                    Button("Block sender…") { confirmation = "ignore" }
                    spam
                } label: { Image(systemName: "ellipsis") }.menuIndicator(.hidden).fixedSize()
            }
            Button { expanded.toggle() } label: {
                HStack {
                    Text(locale.desktopText("To  ") + message.to.map(\.displayName).joined(separator: ", ")).lineLimit(1)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                }
            }.foregroundStyle(theme.textSecondary)
            if expanded {
                VStack(alignment: .leading, spacing: 5) {
                    Text(locale.desktopText("From  ") + message.fromLabel)
                    Text(locale.desktopText("Reply to  ") + ((message.replyTo?.isEmpty == false ? message.replyTo : message.from) ?? []).map(\.displayName).joined(separator: ", "))
                    Text(locale.desktopText("To  ") + message.to.map(\.displayName).joined(separator: ", "))
                    if let cc = message.cc, !cc.isEmpty { Text(locale.desktopText("Cc  ") + cc.map(\.displayName).joined(separator: ", ")) }
                    Text(locale.desktopText("Date  ") + message.dateLabel)
                    Text("Encryption details unavailable")
                    Button("Find out more") { showSecurity = true }.foregroundStyle(theme.accent)
                }.textSelection(.enabled)
            }
        }.buttonStyle(.plain).padding(12).background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 12))
    }

    private func reactionButton(_ anchor: String) -> some View {
        Button { reactionAnchor = anchor } label: {
            Label("Send an emoji reply", systemImage: "face.smiling").labelStyle(.iconOnly)
        }
        .help("Send an emoji reply")
        .popover(isPresented: Binding(get: { reactionAnchor == anchor }, set: { if !$0 { reactionAnchor = "" } })) {
            reactions().padding().frame(minWidth: 410)
        }
    }

    private func action(_ name: String, destination: String? = nil, labelName: String? = nil, delay: TimeInterval? = nil) {
        Task {
            guard model.mailOverview?.mailboxUser == overview.mailboxUser, model.selectedMailMessageID == message.id else { return }
            var succeeded = false
            await model.runMailAction(name, message: message, targetMailboxId: name == "snooze" ? folder : destination,
                                      labelName: labelName, snoozedUntil: delay.map { Date().addingTimeInterval($0) }) {
                succeeded = true
                if ["move", "archive", "trash", "restore", "junk", "ham", "ignore", "label", "snooze"].contains(name),
                   model.selectedMailMessageID == message.id {
                    model.mailReaderVisible = false
                }
            }
            notice = succeeded ? (name == "report-illegal" ? "Report submitted." : "") : model.mailSummary
        }
    }

    private func addReminder() {
        addingReminder = true
        Task {
            defer { addingReminder = false }
            do {
                let body = try JSONEncoder().encode(["messageId": message.id, "mailboxUser": overview.mailboxUser ?? ""])
                _ = try await model.requestPrettyText(model.settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("mail/reminders"),
                                                      method: "POST", body: body, authenticated: true)
                notice = "Added to Mail reminders."
            } catch { notice = error.localizedDescription }
        }
    }

    private func printMail() {
        let printView = NSTextView(frame: NSRect(x: 0, y: 0, width: 510, height: 700))
        printView.string = [message.subjectLabel, message.fromLabel, message.dateLabel, "", message.bodyText].joined(separator: "\n")
        printView.textColor = .black
        printView.backgroundColor = .white
        printView.isVerticallyResizable = true
        printView.sizeToFit()
        NSPrintOperation(view: printView).run()
    }
}
