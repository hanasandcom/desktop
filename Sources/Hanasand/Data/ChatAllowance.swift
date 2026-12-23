import Foundation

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
