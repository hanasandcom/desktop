import SwiftUI

struct ChatAllowance {
    let limit: Int
    let used: Int
    let remaining: Int
    let reset: Date?
    let credits: Int?
    let coverage: String?
    let plan: String?

    var fraction: Double? { limit > 0 ? Double(used) / Double(limit) : nil }

    init?(account: AccountSubscriptionEnvelope, now: Date) {
        guard let quota = account.quotas.first(where: { $0.key == "aiMessagesPerDay" }),
              let total = quota.limit, total >= 0,
              let spent = quota.used, (0...total).contains(spent),
              quota.remaining == total - spent else { return nil }
        if let raw = quota.resetsAt {
            let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
            guard let date = (try? Date(raw, strategy: style)) ?? (try? Date(raw, strategy: .iso8601)),
                  date > now else { return nil }
            reset = date
        } else { reset = nil }
        limit = total
        used = spent
        remaining = total - spent
        credits = account.credits
        coverage = account.aiCoverage
        plan = account.subscription?.planId
    }

    func source(_ locale: Locale) -> String? {
        switch coverage {
        case "subscription":
            guard let plan else { return locale.desktopText("Using subscription") }
            return String(format: locale.desktopText("Covered by your %@ subscription"),
                          plan.replacingOccurrences(of: "_", with: " ").capitalized)
        case "credits": return locale.desktopText("Using credits")
        case "free": return locale.desktopText("Using free allowance")
        case "exhausted": return locale.desktopText("No allowance or credits remaining")
        default: return nil
        }
    }
}

struct SidebarUsageButton: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var phase
    @State private var presented = false
    @State private var usage: ChatAllowance?
    @State private var loading = true
    @State private var refresh = UUID()

    var body: some View {
        let hint = usage.map(summary) ?? locale.desktopText(loading ? "Loading usage…" : "Usage unavailable")
        Button { presented.toggle() } label: {
            ZStack {
                Circle().stroke(theme.textTertiary.opacity(0.36), lineWidth: 2)
                if let fraction = usage?.fraction {
                    Circle().trim(from: 0, to: fraction)
                        .stroke(theme.textSecondary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                if usage != nil {
                    RoundedRectangle(cornerRadius: 1.6).fill(theme.textTertiary)
                        .frame(width: 7, height: 7).rotationEffect(.degrees(45))
                } else if loading {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "questionmark").font(.caption)
                }
            }
            .frame(width: 21, height: 21)
            .padding(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hint)
        .accessibilityLabel("AI usage")
        .accessibilityValue(Text(verbatim: hint))
        .popover(isPresented: $presented, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 12) {
                if let usage {
                    if let source = usage.source(locale) {
                        Text(verbatim: source).foregroundStyle(theme.textSecondary)
                        Divider()
                    }
                    LabeledContent("Daily limit", value: summary(usage))
                    if let fraction = usage.fraction { ProgressView(value: fraction).tint(theme.accent) }
                    LabeledContent("Credits", value: usage.credits.map { $0.formatted(.number.locale(locale)) }
                                   ?? locale.desktopText("Unavailable"))
                    if let reset = usage.reset {
                        Text(verbatim: model.quotaResetLabel(reset)).font(.caption).foregroundStyle(theme.textSecondary)
                    }
                } else if loading {
                    ProgressView("Loading usage…").controlSize(.small)
                } else {
                    HStack {
                        Text("Usage unavailable")
                        Spacer()
                        Button("Retry") { refresh = UUID() }
                    }
                }
                Divider()
                Button {
                    presented = false
                    model.openNativeDashboard(path: "/subscription", label: locale.desktopText("Subscription"), loadData: false)
                } label: {
                    Text("Manage usage").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 13))
            .foregroundStyle(theme.text)
            .frame(width: 280)
            .padding(16)
            .background(theme.cardRaised)
        }
        .onChange(of: presented) { _, open in if open { refresh = UUID() } }
        .onChange(of: phase) { _, state in if state == .active { refresh = UUID() } }
        .task(id: [refresh, model.usageRevision]) { await watchUsage() }
    }

    private func summary(_ daily: ChatAllowance) -> String {
        guard let fraction = daily.fraction else { return locale.desktopText("No daily allowance") }
        let percent = (1 - fraction).formatted(.percent.locale(locale).precision(.fractionLength(0...1)))
        return String(format: locale.desktopText("%@ used · %@ left"), "\(daily.used)/\(daily.limit)", percent)
    }

    private func watchUsage() async {
        guard !model.isVisualFixture, model.hasHanasandAuth, !model.isProfileIdentityImpersonating,
              let base = URL(string: model.settings.apiBaseURL),
              let client = try? AccountSubscriptionClient(baseURL: base, userID: model.userIDForRequests,
                 token: model.authTokenForRequests, impersonationToken: model.settings.impersonationToken)
        else { usage = nil; loading = false; return }
        while !Task.isCancelled {
            if let reset = usage?.reset, reset <= Date() { usage = nil }
            loading = true
            let response = try? await client.load()
            guard !Task.isCancelled else { return }
            usage = response.flatMap { ChatAllowance(account: $0, now: Date()) }
            loading = false
            let interval: Double = presented ? 15 : 60
            let delay = min(interval, usage?.reset?.timeIntervalSinceNow ?? interval)
            do { try await Task.sleep(for: .seconds(max(1, delay))) } catch { return }
        }
    }
}
