import SwiftUI

extension MailNativePanel {
    func filtersPanel(_ overview: MailOverviewEnvelope) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("Rules").font(.headline)
            TextField("Rule name", text: $model.mailFilterName)
            Picker("Match in", selection: $model.mailFilterField) {
                ForEach(MailFilterPayload.CriteriaField.allCases) { field in
                    Text(LocalizedStringKey(field.title)).tag(field)
                }
            }
            .pickerStyle(.menu)
            TextField("Contains…", text: $model.mailFilterContains)
            TextField("Move to mailbox", text: $model.mailFilterTargetMailbox)
            Toggle("Mark read after moving", isOn: $model.mailFilterMarkRead)
                .toggleStyle(.checkbox)
            Button("Add rule") { Task { await model.createMailFilter() } }
                .disabled([model.mailFilterName, model.mailFilterContains, model.mailFilterTargetMailbox]
                    .contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            ForEach(overview.filters ?? []) { filter in
                Divider()
                HStack(alignment: .top) {
                    Image(systemName: filter.enabled == false ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        .accessibilityLabel(filter.enabled == false ? "Disabled" : "Enabled")
                    VStack(alignment: .leading) {
                        Text(filter.name).font(.headline)
                        Text(filter.ruleLabel).font(.caption).foregroundStyle(theme.textSecondary).textSelection(.enabled)
                    }
                    Spacer()
                    Button("Delete", role: .destructive) { Task { await model.deleteMailFilter(filter) } }
                }
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    var mailFilterSourceMessages: [MailOverviewEnvelope.Message] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty {
            return overview?.messages ?? []
        }
        guard model.mailSearchQuery.lowercased() == query else { return [] }
        return model.mailSearchResults
    }

    var filteredMessages: [MailOverviewEnvelope.Message] {
        mailFilterSourceMessages.filter { message in
            quickFilter.matches(
                isRead: message.isRead,
                isFlagged: message.isFlagged,
                hasAttachment: message.hasAttachment == true || !(message.attachments ?? []).isEmpty
            )
        }
    }
}
