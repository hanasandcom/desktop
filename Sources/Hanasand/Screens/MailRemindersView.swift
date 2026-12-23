import SwiftUI

struct MailRemindersView: View {
    private struct Response: Decodable { let reminders: [Reminder] }
    private struct Reminder: Decodable, Identifiable {
        let id: String
        let messageId: String
        let subject: String
        let sender: String

        enum CodingKeys: CodingKey { case id, messageId, subject, sender }
        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            if let text = try? fields.decode(String.self, forKey: .id) { id = text }
            else { id = String(try fields.decode(Int64.self, forKey: .id)) }
            messageId = try fields.decode(String.self, forKey: .messageId)
            subject = try fields.decodeIfPresent(String.self, forKey: .subject) ?? ""
            sender = try fields.decodeIfPresent(String.self, forKey: .sender) ?? ""
        }
    }

    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.desktopTheme) private var theme
    let mailboxUser: String
    @State private var reminders: [Reminder] = []
    @State private var loading = false
    @State private var errorText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Mail reminders").font(.title2.bold())
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
                Button("Close") { dismiss() }
            }
            if !errorText.isEmpty { Text(errorText).foregroundStyle(theme.danger) }
            if reminders.isEmpty && !loading && errorText.isEmpty { Text("No reminders.") }
            List(reminders) { item in
                HStack {
                    Button { Task { await open(item) } } label: {
                        VStack(alignment: .leading) {
                            (item.subject.isEmpty ? Text("No subject") : Text(item.subject)).font(.headline)
                            Text(item.sender).foregroundStyle(theme.textSecondary)
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button("Done") { Task { await complete(item) } }
                }.padding(.vertical, 5)
            }.scrollContentBackground(.hidden).disabled(loading)
        }.padding(20).frame(width: 540, height: 420).background(theme.card).foregroundStyle(theme.text)
        .task { await load() }
    }

    private func load() async {
        loading = true
        errorText = ""
        defer { loading = false }
        do {
            let endpoint = model.settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("mail/reminders")
            let response: Response = try await model.requestJSON(
                endpoint.appending(queryItems: [URLQueryItem(name: "mailboxUser", value: mailboxUser)]), authenticated: true)
            reminders = response.reminders
        } catch { errorText = error.localizedDescription }
    }

    private func complete(_ item: Reminder) async {
        guard UInt64(item.id) != nil else { return }
        loading = true
        errorText = ""
        defer { loading = false }
        do {
            let endpoint = model.settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("mail/reminders/\(item.id)")
            _ = try await model.requestPrettyText(endpoint, method: "DELETE", authenticated: true)
            reminders.removeAll { $0.id == item.id }
        } catch { errorText = error.localizedDescription }
    }

    private func open(_ item: Reminder) async {
        loading = true
        defer { loading = false }
        do {
            let endpoint = model.settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("mail/overview")
            let url = endpoint.appending(queryItems: [URLQueryItem(name: "mailboxUser", value: mailboxUser),
                                                       URLQueryItem(name: "messageId", value: item.messageId)])
            let result: MailOverviewEnvelope = try await model.requestJSON(url, authenticated: true)
            guard !Task.isCancelled, result.mailboxUser == mailboxUser, model.mailOverview?.mailboxUser == mailboxUser,
                  result.selectedMessage?.id == item.messageId else { throw URLError(.resourceUnavailable) }
            model.mailOverview = result
            model.selectedMailboxID = result.selectedMailboxId ?? ""
            model.selectedMailMessageID = item.messageId
            model.mailReaderVisible = true
            dismiss()
        } catch { errorText = error.localizedDescription }
    }
}
