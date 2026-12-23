import SwiftUI

struct MailTranslationBanner: View {
    private struct Translation: Decodable { let translated: String }
    @Environment(\.locale) private var locale
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    let messageID: String
    let mailboxUser: String
    @AppStorage("mailHideTranslationBanner") private var never = false
    @State private var hidden = false
    @State private var info = false
    @State private var translating = false
    @State private var translated = ""
    @State private var errorText = ""
    @State private var target: DesktopLanguage?

    var body: some View {
        if !hidden && !never {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Spacer()
                    if translating { ProgressView().controlSize(.small) }
                    Button(locale.desktopText("Translate to ") + (target ?? model.selectedLanguage).name) { translate() }
                    Menu {
                        ForEach(DesktopLanguage.settingsOrder) { language in
                            Button(language.name) { target = language; translate(to: language) }
                        }
                        Divider()
                        Button("Never show translation suggestions") { never = true }
                    } label: { Image(systemName: "chevron.down") }.menuIndicator(.hidden).fixedSize()
                    Button { info = true } label: { Image(systemName: "info.circle") }.help("About translation")
                    Spacer()
                    Button { hidden = true } label: { Image(systemName: "xmark") }.help("Hide translation")
                }.buttonStyle(.borderless).disabled(translating)
                if !translated.isEmpty { Text(translated).textSelection(.enabled) }
                if !errorText.isEmpty { Text(errorText).foregroundStyle(theme.danger) }
            }.padding(10).background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 12))
            .sheet(isPresented: $info) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("About translation").font(.headline)
                    Text("The email is sent encrypted to an anonymous Hanasand AI chat for translation. The contents are not readable by anyone else than you, and never stored in history.")
                    Button("Done") { info = false }.keyboardShortcut(.defaultAction)
                }.padding(24).frame(width: 420).background(theme.card).foregroundStyle(theme.text)
            }
        }
    }

    private func translate(to language: DesktopLanguage? = nil) {
        translating = true
        translated = ""
        errorText = ""
        let targetCode = (language ?? target ?? model.selectedLanguage).rawValue
        Task {
            defer { translating = false }
            do {
                let endpoint = model.settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("mail/message/\(messageID)/translate")
                let body = try JSONEncoder().encode(["mailboxUser": mailboxUser, "language": targetCode])
                let result: Translation = try await model.requestJSON(endpoint, method: "POST", body: body, authenticated: true)
                translated = result.translated
            } catch { errorText = error.localizedDescription }
        }
    }
}
