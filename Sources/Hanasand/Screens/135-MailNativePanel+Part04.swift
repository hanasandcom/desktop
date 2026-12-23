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

    func loadSelectedMessageReputation() async {
        guard let overview, let message = overview.selectedMessage, let mailboxUser = overview.mailboxUser,
              message.hasHTMLBody || !(message.attachments ?? []).isEmpty else {
            messageReputation = nil
            messageReputationError = ""
            messageReputationPending = false
            approvedRemoteImageMessageID = nil
            inlineImageContents = [:]
            inlineImageTokensByCID = [:]
            return
        }
        let messageID = message.id
        messageReputation = nil
        messageReputationError = ""
        messageReputationPending = true
        approvedRemoteImageMessageID = nil
        inlineImageContents = [:]
        inlineImageTokensByCID = [:]
        do {
            let response = try await model.loadMailMessageReputation(
                messageID: messageID,
                mailboxUser: mailboxUser,
                html: message.htmlBody ?? "",
                attachmentIDs: Set((message.attachments ?? []).map(\.blobId))
            )
            guard !Task.isCancelled, selectedMessage?.id == messageID,
                  model.mailOverview?.mailboxUser == mailboxUser else { return }
            messageReputation = response
            messageReputationPending = false
            var imageContents: [String: MailInlineImageContent] = [:]
            var tokensByCID: [String: String] = [:]
            var totalImageBytes = 0
            for attachment in MailMessageSafety.eligibleInlineAttachments(message.attachments ?? [], reputations: response.attachments) {
                guard !Task.isCancelled, selectedMessage?.id == messageID,
                      model.mailOverview?.mailboxUser == mailboxUser else { return }
                do {
                    guard let image = try await model.loadMailInlineImage(attachment, mailboxUser: mailboxUser),
                          totalImageBytes + image.data.count <= MailMessageSafety.maximumInlineImageTotalBytes,
                          let cid = attachment.cid,
                          let token = String(imageContents.count).addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { continue }
                    imageContents[token] = image
                    tokensByCID[cid] = token
                    totalImageBytes += image.data.count
                } catch {
                    continue
                }
            }
            guard !Task.isCancelled, selectedMessage?.id == messageID,
                  model.mailOverview?.mailboxUser == mailboxUser else { return }
            inlineImageContents = imageContents
            inlineImageTokensByCID = tokensByCID
        } catch {
            guard !Task.isCancelled, selectedMessage?.id == messageID else { return }
            messageReputationError = "Safety status unavailable. External images and attachments remain blocked."
            messageReputationPending = false
        }
    }

    func loadSelectedMessageReactions() async {
        guard let message = selectedMessage, let mailboxUser = overview?.mailboxUser else {
            mailReactions = nil
            mailReactionsPending = false
            mailReactionNotice = ""
            mailReactionError = ""
            return
        }
        let messageID = message.id
        mailReactions = nil
        mailReactionsPending = true
        mailReactionNotice = ""
        mailReactionError = ""
        do {
            let result = try await model.loadMailReactions(messageID: messageID, mailboxUser: mailboxUser)
            guard !Task.isCancelled, selectedMessage?.id == messageID, overview?.mailboxUser == mailboxUser else { return }
            mailReactions = result
            mailReactionsPending = false
        } catch {
            guard !Task.isCancelled, selectedMessage?.id == messageID else { return }
            mailReactionsPending = false
            mailReactionError = error.localizedDescription
        }
    }

    func sendSelectedMailReaction(_ emoji: String, message: MailOverviewEnvelope.Message, overview: MailOverviewEnvelope) {
        guard MailReactionRequest.supportedEmojis.contains(emoji), let mailboxUser = overview.mailboxUser,
              overview.canSend, mailReactionSendingEmoji == nil else { return }
        let key = "\(mailboxUser)|\(message.id)|\(emoji)"
        let alreadyReacted = mailReactions?.mine.contains(emoji) == true
        guard mailReactionSendGuard.begin(key: key, alreadyReacted: alreadyReacted) else { return }
        let idempotencyKey = MailReactionIdempotencyStore.shared.key(
            mailboxUser: mailboxUser, messageID: message.id, emoji: emoji
        )
        mailReactionSendingEmoji = emoji
        mailReactionNotice = ""
        mailReactionError = ""
        var succeeded = false
        Task { @MainActor in
            defer {
                mailReactionSendGuard.finish(key: key, succeeded: succeeded)
                mailReactionSendingEmoji = nil
            }
            do {
                try await model.sendMailReaction(
                    messageID: message.id, mailboxUser: mailboxUser, emoji: emoji, idempotencyKey: idempotencyKey
                )
                succeeded = true
                guard selectedMessage?.id == message.id, self.overview?.mailboxUser == mailboxUser else { return }
                var updated = mailReactions ?? MailReactionsEnvelope(counts: [:], mine: [])
                updated.counts[emoji, default: 0] += 1
                if !updated.mine.contains(emoji) { updated.mine.append(emoji) }
                mailReactions = updated
                mailReactionNotice = "Reaction reply sent."
            } catch {
                guard selectedMessage?.id == message.id, self.overview?.mailboxUser == mailboxUser else { return }
                mailReactionError = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    func messageReader(_ overview: MailOverviewEnvelope) -> some View {
        if let message = selectedMessage {
            MailReaderView(message: message, overview: overview) { light, autoFit in
                mailBody(message, light: light, autoFit: autoFit)
            } reactions: {
                mailReactionControls(message: message, overview: overview)
            } attachments: {
                if let files = message.attachments, !files.isEmpty {
                    MailAttachmentStrip(files: files, mailboxUser: overview.mailboxUser ?? "",
                                        reputation: messageReputation?.messageId == message.id ? messageReputation : nil,
                                        pending: messageReputationPending,
                                        safetyLabel: attachmentSafetyLabel)
                }
            }
            .id("\(overview.mailboxUser ?? "")|\(message.id)")
        } else {
            Button("Back to messages") { showsMessageReader = false }
        }
    }

    @ViewBuilder
    private func mailBody(_ message: MailOverviewEnvelope.Message, light: Bool, autoFit: Bool) -> some View {
        if message.hasHTMLBody {
            let remoteURLs = MailMessageSafety.remoteImageURLs(in: message.htmlBody ?? "")
            let safeRemoteURLs = (messageReputation?.messageId == message.id ? messageReputation?.remoteUrls ?? [] : [])
                .filter { $0.reputation.isKnownClear }
                .map(\.url)
            if !remoteURLs.isEmpty {
                HStack(spacing: 9) {
                    Image(systemName: messageReputationPending ? "hourglass" : "hand.raised.fill")
                        .foregroundStyle(theme.accent)
                    if messageReputationPending {
                        Text("Checking remote image safety…")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.textSecondary)
                    } else if !messageReputationError.isEmpty {
                        Text(messageReputationError)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.textSecondary)
                    } else {
                        Text(approvedRemoteImageMessageID == message.id
                             ? "Safe remote images are loaded."
                             : "Remote images are blocked by default. \(safeRemoteURLs.count) safe image\(safeRemoteURLs.count == 1 ? "" : "s") available.")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.textSecondary)
                        if !safeRemoteURLs.isEmpty {
                            ActionButton(title: approvedRemoteImageMessageID == message.id ? "Hide remote images" : "Load safe remote images",
                                         icon: approvedRemoteImageMessageID == message.id ? "eye.slash" : "eye") {
                                approvedRemoteImageMessageID = approvedRemoteImageMessageID == message.id ? nil : message.id
                            }
                        }
                        if approvedRemoteImageMessageID != message.id && !safeRemoteURLs.isEmpty {
                            Text("Loading makes requests to external image hosts and may reveal your IP address.")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(theme.textTertiary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            MailSafeHTMLBodyView(
                html: message.renderedHTML(inlineImageTokensByCID: inlineImageTokensByCID, light: light, autoFit: autoFit),
                approvedRemoteURLs: approvedRemoteImageMessageID == message.id ? safeRemoteURLs : [],
                inlineImageContents: inlineImageContents,
                configuredWebsiteBaseURL: model.settings.websiteBaseURL,
                onOpenURL: { model.openURL($0, label: "Mail link") }
            )
                .frame(height: 340)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else {
            (message.bodyText.isEmpty ? Text("No plain text body returned.") : Text(message.bodyText))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(light ? Color.black : theme.textSecondary)
                .textSelection(.enabled)
                .lineSpacing(4)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(14)
                .background(light ? Color.white : theme.backgroundElevated.opacity(0.72))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    func mailReactionControls(message: MailOverviewEnvelope.Message, overview: MailOverviewEnvelope) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Choose an emoji to send it as a reply to the sender.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.textSecondary)
            HStack(spacing: 7) {
                ForEach(MailReactionRequest.supportedEmojis, id: \.self) { emoji in
                    let selected = mailReactions?.mine.contains(emoji) == true
                    Button {
                        sendSelectedMailReaction(emoji, message: message, overview: overview)
                    } label: {
                        Text("\(emoji)  \(mailReactions?.counts[emoji] ?? 0)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(selected ? theme.accent : theme.text)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(selected ? theme.accent.opacity(0.14) : theme.cardRaised, in: Capsule())
                            .overlay(Capsule().stroke(selected ? theme.accent.opacity(0.45) : theme.divider, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(mailReactionsPending || mailReactionSendingEmoji != nil || selected || !overview.canSend || mailReactions == nil)
                    .accessibilityLabel("Send \(emoji) reaction reply")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                if mailReactionSendingEmoji != nil {
                    ProgressView().controlSize(.small)
                    Text("Sending reply…")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                } else if !overview.canSend {
                    Text("This mailbox cannot send replies.")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.textTertiary)
                }
            }
            if !mailReactionError.isEmpty {
                Text(LocalizedStringKey(mailReactionError))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.danger)
                    .accessibilityAddTraits(.updatesFrequently)
            } else if !mailReactionNotice.isEmpty {
                Text(LocalizedStringKey(mailReactionNotice))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if mailReactionsPending {
                ProgressView("Loading reactions…").controlSize(.small)
            } else if mailReactions == nil, !mailReactionError.isEmpty {
                Button("Retry loading reactions") {
                    Task { await loadSelectedMessageReactions() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.accent)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.card.opacity(0.7), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(theme.divider, lineWidth: 1))
    }

    func attachmentSafetyLabel(_ reputation: MailResourceReputation?) -> String {
        guard let reputation else { return "VirusTotal status unavailable; download blocked." }
        if reputation.status == "known", let flagged = reputation.flagged, flagged > 0 {
            return "Download blocked: \(flagged) of \(reputation.total.map { String($0) } ?? "?") scanners flagged this file."
        }
        if reputation.isKnownClear {
            return "VirusTotal: 0 / \(reputation.total.map { String($0) } ?? "?") scanners flagged."
        }
        if reputation.status == "unknown" { return "No VirusTotal report; download blocked." }
        return "VirusTotal status unavailable; download blocked."
    }
}

struct MailSafeHTMLBodyView: NSViewRepresentable {
    let html: String
    let approvedRemoteURLs: [String]
    let inlineImageContents: [String: MailInlineImageContent]
    let configuredWebsiteBaseURL: String
    let onOpenURL: (String) -> Void

    private var securedHTML: String {
        MailMessageSafety.frameHTML(html, approvedRemoteURLs: approvedRemoteURLs)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.setURLSchemeHandler(context.coordinator.inlineImageHandler, forURLScheme: MailMessageSafety.inlineImageScheme)
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.setValue(false, forKey: "drawsBackground")
        view.navigationDelegate = context.coordinator
        context.coordinator.load(securedHTML, in: view)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.configuredWebsiteBaseURL = configuredWebsiteBaseURL
        context.coordinator.onOpenURL = onOpenURL
        context.coordinator.inlineImageHandler.update(inlineImageContents)
        context.coordinator.load(securedHTML, in: view)
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        private var loadedHTML: String?
        let inlineImageHandler: MailInlineImageSchemeHandler
        var configuredWebsiteBaseURL: String
        var onOpenURL: (String) -> Void

        init(inlineImageContents: [String: MailInlineImageContent], configuredWebsiteBaseURL: String, onOpenURL: @escaping (String) -> Void) {
            inlineImageHandler = MailInlineImageSchemeHandler(inlineImageContents)
            self.configuredWebsiteBaseURL = configuredWebsiteBaseURL
            self.onOpenURL = onOpenURL
        }

        func load(_ html: String, in webView: WKWebView) {
            guard loadedHTML != html else { return }
            loadedHTML = html
            webView.loadHTMLString(html, baseURL: nil)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if BrowserWorkspaceModel.isHanasandOwnedURL(url.absoluteString, configuredWebsiteBaseURL: configuredWebsiteBaseURL) {
                onOpenURL(url.absoluteString)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(inlineImageContents: inlineImageContents, configuredWebsiteBaseURL: configuredWebsiteBaseURL, onOpenURL: onOpenURL)
    }
}

final class MailInlineImageSchemeHandler: NSObject, WKURLSchemeHandler {
    private let lock = NSLock()
    private var inlineImageContents: [String: MailInlineImageContent]

    init(_ inlineImageContents: [String: MailInlineImageContent]) {
        self.inlineImageContents = inlineImageContents
    }

    func update(_ contents: [String: MailInlineImageContent]) {
        lock.lock()
        inlineImageContents = contents
        lock.unlock()
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              url.scheme == MailMessageSafety.inlineImageScheme,
              url.host == "inline", url.query == nil, url.fragment == nil,
              url.pathComponents.count == 2,
              let token = url.pathComponents.last else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        lock.lock()
        let image = inlineImageContents[token]
        lock.unlock()
        guard let image else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let response = URLResponse(url: url, mimeType: image.mimeType, expectedContentLength: image.data.count, textEncodingName: nil)
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(image.data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}
