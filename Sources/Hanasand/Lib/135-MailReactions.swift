import Foundation

struct MailReactionsEnvelope: Decodable, Equatable {
    var counts: [String: Int]
    var mine: [String]

    func validated() -> MailReactionsEnvelope {
        let allowed = MailReactionRequest.supportedEmojis
        return MailReactionsEnvelope(
            counts: counts.filter { allowed.contains($0.key) && $0.value >= 0 },
            mine: Array(Set(mine.filter(allowed.contains))).sorted()
        )
    }
}

struct MailReactionReceipt: Decodable {
    let ok: Bool
    let emoji: String
    let sent: Bool
    let messageID: String?

    private enum CodingKeys: String, CodingKey { case ok, emoji, sent, messageID = "messageId" }
}

enum MailReactionRequest {
    static let supportedEmojis = ["👍", "❤️", "😂", "😮", "🙏"]

    static func makeURL(baseURL: URL, mailboxUser: String, messageID: String, includesMailboxQuery: Bool) throws -> URL {
        let mailbox = mailboxUser.trimmingCharacters(in: .whitespacesAndNewlines)
        let message = messageID.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        guard !mailbox.isEmpty, mailbox.utf8.count <= 256, !message.isEmpty, message.utf8.count <= 512,
              let encodedMessage = message.addingPercentEncoding(withAllowedCharacters: safeCharacters),
              var components = URLComponents(url: baseURL.appendingAPIPath("mail/message"), resolvingAgainstBaseURL: false) else {
            throw MailMessageSafetyError.invalidRequest
        }
        components.percentEncodedPath += "/\(encodedMessage)/reactions"
        if includesMailboxQuery {
            components.queryItems = [URLQueryItem(name: "mailboxUser", value: mailbox)]
        }
        guard let url = components.url, url.usesSecureHanasandTransport else {
            throw MailMessageSafetyError.invalidRequest
        }
        return url
    }
}

struct MailReactionSendGuard {
    private(set) var pending = Set<String>()
    private(set) var sent = Set<String>()

    mutating func begin(key: String, alreadyReacted: Bool) -> Bool {
        guard !key.isEmpty, !alreadyReacted, !pending.contains(key), !sent.contains(key) else { return false }
        pending.insert(key)
        return true
    }

    mutating func finish(key: String, succeeded: Bool) {
        pending.remove(key)
        if succeeded { sent.insert(key) }
    }
}

@MainActor
final class MailReactionIdempotencyStore {
    static let shared = MailReactionIdempotencyStore()

    private let defaults: UserDefaults
    private let storageKey = "hanasand.mail.reaction-idempotency.v1"
    private var values: [String: String]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        values = defaults.dictionary(forKey: storageKey) as? [String: String] ?? [:]
    }

    func key(mailboxUser: String, messageID: String, emoji: String) -> String {
        let storageID = [mailboxUser, messageID, emoji].joined(separator: "\u{1f}")
        if let existing = values[storageID] { return existing }
        let created = UUID().uuidString.lowercased()
        values[storageID] = created
        defaults.set(values, forKey: storageKey)
        return created
    }
}

extension DesktopAgentModel {
    func loadMailReactions(messageID: String, mailboxUser: String) async throws -> MailReactionsEnvelope {
        let url = try MailReactionRequest.makeURL(
            baseURL: settings.apiBaseURL.normalizedBaseURL,
            mailboxUser: mailboxUser,
            messageID: messageID,
            includesMailboxQuery: true
        )
        let response: MailReactionsEnvelope = try await requestJSON(url, authenticated: true)
        return response.validated()
    }

    func sendMailReaction(messageID: String, mailboxUser: String, emoji: String, idempotencyKey: String) async throws {
        guard MailReactionRequest.supportedEmojis.contains(emoji), UUID(uuidString: idempotencyKey) != nil else {
            throw MailReactionError.unsupportedEmoji
        }
        let url = try MailReactionRequest.makeURL(
            baseURL: settings.apiBaseURL.normalizedBaseURL,
            mailboxUser: mailboxUser,
            messageID: messageID,
            includesMailboxQuery: false
        )
        let payload = try JSONEncoder().encode(MailReactionPayload(mailboxUser: mailboxUser, emoji: emoji))
        let receipt: MailReactionReceipt = try await requestJSON(
            url, method: "POST", body: payload, authenticated: true, idempotencyKey: idempotencyKey
        )
        guard receipt.ok, receipt.emoji == emoji, receipt.sent else {
            throw MailReactionError.unconfirmed
        }
    }
}

private struct MailReactionPayload: Encodable {
    let mailboxUser: String
    let emoji: String
}

private enum MailReactionError: LocalizedError {
    case unsupportedEmoji
    case unconfirmed

    var errorDescription: String? {
        switch self {
        case .unsupportedEmoji: "Choose a supported emoji reaction."
        case .unconfirmed: "The mail service could not confirm the reaction reply."
        }
    }
}
