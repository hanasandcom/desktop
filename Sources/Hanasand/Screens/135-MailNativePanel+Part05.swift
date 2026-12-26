import AppKit
import ApplicationServices
import Combine
import CryptoKit
import Darwin
import Foundation
import Network
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

extension MailNativePanel {

    @MainActor static func discardDraft(_ model: DesktopAgentModel) {
        guard !model.mailSendIsInFlight else { return }
        model.mailComposeTo = ""
        model.mailComposeCc = ""
        model.mailComposeBcc = ""
        model.mailComposeReplyTo = ""
        model.mailComposeSubject = ""
        model.mailComposeBody = ""
        model.mailDraftAttachments = []
        model.beginNewMailDraft()
        model.mailComposerExpanded = false
    }

    func composeSheet(_ overview: MailOverviewEnvelope) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let address = overview.mailboxAddress { HStack { Text("From").frame(width: 86, alignment: .leading); Text(address) } }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 10)], spacing: 10) {
                mailField("To", text: $model.mailComposeTo, placeholder: "name@example.com")
                mailField("Cc", text: $model.mailComposeCc, placeholder: "optional")
                mailField("Bcc", text: $model.mailComposeBcc, placeholder: "optional")
                mailField("Reply-To", text: $model.mailComposeReplyTo, placeholder: "optional")
            }
            mailField("Subject", text: $model.mailComposeSubject, placeholder: "Subject")
            if let recipients = overview.recentRecipients, !recipients.isEmpty {
                Menu("Recent recipients") {
                    ForEach(recipients.prefix(12)) { recipient in
                        Button(recipient.displayName) { model.addRecentRecipientToCompose(recipient) }
                    }
                }.fixedSize()
            }
            TextField("Message", text: $model.mailComposeBody, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.text)
                .lineLimit(6...12)
                .padding(11)
                .background(theme.field)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            if !model.mailDraftAttachments.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 8)], spacing: 8) {
                    ForEach(model.mailDraftAttachments) { attachment in
                        HStack(spacing: 8) {
                            Image(systemName: "paperclip")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(attachment.name)
                                    .font(.system(size: 12, weight: .bold))
                                    .lineLimit(1)
                                Text("\(attachment.type) · \(formatBytes(attachment.size))")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.textTertiary)
                            }
                            Spacer()
                            Button("Remove") { model.removeMailAttachment(attachment) }
                                .buttonStyle(.plain)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(theme.danger)
                        }
                        .padding(10)
                        .background(theme.cardRaised)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }

            HStack {
                Button("Attach", systemImage: "paperclip") { model.addMailAttachment() }
                Spacer()
                Button("Discard", role: .destructive) { confirmDiscard = true }
                    .confirmationDialog("Discard draft?", isPresented: $confirmDiscard) {
                        Button("Discard", role: .destructive) {
                            Self.discardDraft(model)
                        }
                    }
                Button("Send", systemImage: "paperplane.fill") {
                    sendError = ""
                    Task {
                        await model.sendComposedMail()
                        if model.mailComposerExpanded { sendError = model.mailSummary }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!overview.canSend)
            }
            if !sendError.isEmpty { Text(sendError).foregroundStyle(theme.danger) }
        }
        .onDisappear { sendError = "" }
        .disabled(model.mailSendIsInFlight)
    }

    func mailField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        HStack {
            Text(LocalizedStringKey(label)).frame(width: 86, alignment: .leading)
            TextField(LocalizedStringKey(placeholder), text: text).textFieldStyle(.roundedBorder)
                .accessibilityLabel(LocalizedStringKey(label))
        }
    }

    var mailboxTools: some View {
        HStack {
            TextField("New mailbox", text: $model.mailNewMailboxName)
            Button("Create", systemImage: "folder.badge.plus") {
                Task { await model.createMailMailbox() }
            }
            .disabled(model.mailNewMailboxName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}
