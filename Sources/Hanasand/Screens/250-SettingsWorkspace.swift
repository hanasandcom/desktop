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

struct SettingsWorkspace: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    @Environment(\.locale) private var locale
    @State var confirmLogout = false

    var body: some View {
        FeatureWorkspace(title: "Settings", subtitle: "") {
            NativeGroupPanel(title: "Account", subtitle: model.hasHanasandAuth ? "" : "Sign in from the login screen to refresh the session") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: model.hasHanasandAuth ? "checkmark.seal.fill" : "person.crop.circle.badge.exclamationmark")
                            .foregroundStyle(model.hasHanasandAuth ? theme.green : theme.textTertiary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(locale.desktopText(model.hasHanasandAuth ? "Session active" : "Session unavailable"))
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(theme.text)
                            Text(model.settings.userID.isEmpty ? locale.desktopText("Hanasand handles tokens in the background after login.") : model.settings.userID)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(theme.field)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    HStack {
                        Spacer()
                        ActionButton(title: "Log out", icon: "rectangle.portrait.and.arrow.right", tone: .danger) {
                            confirmLogout = true
                        }
                        .disabled(!model.hasHanasandAuth)
                    }
                }
            }

            NativeGroupPanel(title: DesktopCopy.text("language", language: model.selectedLanguage), subtitle: "") {
                HStack(spacing: 8) {
                    ForEach(DesktopLanguage.settingsOrder) { language in
                        DesktopLanguageButton(language: language, isSelected: model.selectedLanguage == language) {
                            model.selectLanguage(language)
                        }
                    }
                    Spacer()
                }
            }

            NativeGroupPanel(title: "Theme", subtitle: "") {
                HStack(spacing: 8) {
                    ForEach(AppearancePreference.allCases) { option in
                        AppearanceOptionButton(option: option, isSelected: model.appearancePreference == option) {
                            model.appearancePreference = option
                        }
                    }
                    Spacer()
                }
            }

        }
        .confirmationDialog("Log out of Hanasand?", isPresented: $confirmLogout) {
            Button("Log out", role: .destructive) {
                Task { await model.logoutFromHanasand() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears the desktop app session and returns to the login screen.")
        }
    }
}
