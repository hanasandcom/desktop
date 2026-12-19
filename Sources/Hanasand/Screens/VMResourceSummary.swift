import SwiftUI

struct VMResourceSummary: View {
    @Environment(\.desktopTheme) private var theme
    let vm: DashboardVM
    var usage: VMUsage? = nil
    var showsUsage = false

    private var statusColor: Color {
        switch vm.status?.lowercased() {
        case "online", "running": theme.success
        case "starting", "stopping", "restarting", "frozen": theme.warning
        case "offline", "error", "failed": theme.danger
        default: theme.textSecondary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text(vm.statusLabel).foregroundStyle(theme.textSecondary)
                if showsUsage {
                    Spacer(minLength: 4)
                    if let stamp = usage?.timestamp {
                        Text("Sample · " + formatDateText(stamp, fallback: stamp))
                            .help(stamp).foregroundStyle(theme.textTertiary).font(.caption)
                    } else {
                        Text("No sample").foregroundStyle(theme.textTertiary).font(.caption)
                    }
                }
            }
            HStack(spacing: 6) {
                pill("CPU", showsUsage ? usage?.cpuLabel : vm.cpuLimit, .blue)
                pill("RAM", showsUsage ? usage?.memoryLabel : vm.memoryLimit, .purple)
            }
            .minimumScaleFactor(0.8)
            .help(showsUsage ? (usage?.timestamp.map { "Last measured " + formatDateText($0, fallback: $0) } ?? "No measurement available") : "Configured limits")
            Divider().overlay(theme.divider)
            Label(vm.ownerLabel, systemImage: "person").foregroundStyle(theme.textSecondary)
        }.font(.system(size: 12, weight: .medium)).lineLimit(1)
    }

    private func pill(_ title: String, _ value: String?, _ color: Color) -> some View {
        Text("\(title) \(value ?? "—")").fontWeight(.semibold)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .foregroundStyle(color).background(color.opacity(0.14), in: Capsule())
    }
}

struct VMDeletionCountdown: View {
    @Environment(\.desktopTheme) private var theme
    let vm: NativeVMInventoryItem

    private var deadline: Date? {
        guard let raw = vm.deleteAfter else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
    }

    var body: some View {
        if vm.isScheduledForDeletion {
            if vm.deletionError?.isEmpty == false {
                Text("Deletion failed for \(vm.name). Refresh to check its status.")
                    .foregroundStyle(theme.danger)
            } else if let deadline {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    if deadline > context.date {
                        Text("Deletion \(deadline, style: .relative) from now · \(deadline.formatted(date: .abbreviated, time: .shortened))")
                    } else { Text("Deletion pending") }
                }.foregroundStyle(theme.warning)
            } else { Text("Scheduled for deletion").foregroundStyle(theme.warning) }
        }
    }
}
