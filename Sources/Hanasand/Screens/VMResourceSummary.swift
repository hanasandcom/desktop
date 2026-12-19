import SwiftUI

struct VMResourceSummary: View {
    @Environment(\.desktopTheme) private var theme
    let vm: DashboardVM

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
            }
            HStack(spacing: 6) {
                pill("CPU", vm.cpuLimit, .blue)
                pill("RAM", vm.memoryLimit, .purple)
            }
            Divider().overlay(theme.divider)
            Label(vm.ownerLabel, systemImage: "person").foregroundStyle(theme.textSecondary)
        }.font(.system(size: 12, weight: .medium))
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
