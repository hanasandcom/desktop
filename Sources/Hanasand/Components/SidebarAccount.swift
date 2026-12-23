import SwiftUI

// Match the gateway's fixed minute window. Other devices sharing the IP are not observable here.
struct DesktopChatUsage {
    static let limit = 10
    private var start: Date?
    private var requests = 0

    mutating func record(at date: Date) {
        if count(at: date) == 0 {
            start = date
            requests = 0
        }
        requests += 1
    }

    func count(at date: Date) -> Int {
        guard let start, (0..<60).contains(date.timeIntervalSince(start)) else { return 0 }
        return requests
    }

    func fraction(at date: Date, quota: AIRateLimitSnapshot?) -> Double {
        if let quota, quota.dailyResetAt.map({ $0 > date }) ?? true, let usage = quota.dailyUsageFraction {
            return usage
        }
        return min(1, Double(count(at: date)) / Double(Self.limit))
    }
}

struct SidebarAccount: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    @Environment(\.locale) private var locale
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
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                usageRing(at: timeline.date)
            }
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

    private func usageRing(at now: Date) -> some View {
        let quota = model.aiRateLimit
        let usage = model.chatUsage
        let fraction = usage.fraction(at: now, quota: quota)
        let daily = quota?.dailyUsageFraction != nil && (quota?.dailyResetAt.map { $0 > now } ?? true)
        let label = daily
            ? String(format: locale.desktopText("Daily quota: %@"), fraction.formatted(.percent.locale(locale)))
            : locale.desktopText("Chat requests from this Mac per minute") + " · \(usage.count(at: now))/\(DesktopChatUsage.limit)"
        let hint = model.isAIRateLimited ? label + " · " + model.quotaResetLabel(quota?.blockedUntil, now: now) : label
        return ZStack {
            Circle().stroke(theme.textTertiary.opacity(0.36), lineWidth: 2)
            Circle().trim(from: 0, to: fraction)
                .stroke(model.isAIRateLimited ? theme.danger : theme.textSecondary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            RoundedRectangle(cornerRadius: 1.6).fill(model.isAIRateLimited ? theme.danger : theme.textTertiary)
                .frame(width: 7, height: 7).rotationEffect(.degrees(45))
        }
        .frame(width: 21, height: 21)
        .padding(5)
        .help(hint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: hint))
    }
}
