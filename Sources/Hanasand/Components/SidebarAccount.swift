import SwiftUI

struct SidebarAccount: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    @State private var account: Identity?

    private struct Identity: Decodable {
        let id: String
        let name: String?
        let avatar: String?
    }

    private var user: String { model.effectiveUserIDForRequests }
    private var profile: DashboardProfile? { model.profile?.id == user ? model.profile : nil }
    private var identity: Identity? { account?.id == user ? account : nil }
    private var name: String {
        let value = (profile?.name ?? identity?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? user : value
    }

    private var avatar: URL? {
        guard let path = profile?.avatar ?? identity?.avatar, !path.isEmpty, !path.hasPrefix("//") else { return nil }
        let base = model.settings.websiteBaseURL.normalizedBaseURL
        guard let url = URL(string: path, relativeTo: base)?.absoluteURL,
              url.scheme?.lowercased() == "https", url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }

    var body: some View {
        let layout = model.sidebarVisible ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 8))
        layout {
            Button { model.selectedSection = .settings } label: {
                HStack(spacing: 9) {
                    AsyncImage(url: avatar) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            Text(String(name.prefix(1)).uppercased())
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(theme.cardRaised)
                        }
                    }
                    .frame(width: 24, height: 24)
                    .clipShape(Circle())
                    if model.sidebarVisible {
                        Text(verbatim: name)
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(7)
                .contentShape(Rectangle())
                .background(model.selectedSection == .settings ? theme.sidebarSelected : Color.clear,
                            in: RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityLabel("Settings")
            .accessibilityValue(Text(verbatim: name))
            SidebarUsageButton()
                .id([user, model.settings.apiBaseURL, String(model.authTokenForRequests.hashValue),
                     String(model.settings.impersonationToken.hashValue)])
        }
        .foregroundStyle(theme.textSecondary)
        .padding(.horizontal, model.sidebarVisible ? 16 : 0)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .task(id: user) {
            account = nil
            let id = user
            guard !model.isVisualFixture, model.hasHanasandAuth, profile == nil, !id.isEmpty,
                  id != ".", id != "..", !id.contains("/") else { return }
            let url = model.settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("user/\(id)")
            let loaded: Identity? = try? await model.accountCredentialJSON(url, authenticated: true)
            guard !Task.isCancelled, loaded?.id == id else { return }
            account = loaded
        }
    }
}
