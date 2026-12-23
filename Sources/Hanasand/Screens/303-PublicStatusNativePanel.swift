import SwiftUI

private enum PublicStatusSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case incidents = "Incidents"
    case history = "Daily history"
    var id: String { rawValue }
}

struct PublicStatusNativePanel: View {
    @Environment(\.desktopTheme) private var theme
    @StateObject private var model = PublicStatusViewModel()
    private let incidentID: String?
    private let selectedSection: String?
    @State private var section: PublicStatusSection

    init(incidentID: String? = nil, selectedSection: String? = nil) {
        let normalizedID = incidentID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.incidentID = normalizedID?.isEmpty == false ? normalizedID : nil
        self.selectedSection = selectedSection
        _section = State(initialValue: Self.section(for: selectedSection, incidentID: normalizedID))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    sectionPicker
                    Spacer(minLength: 8)
                    refreshButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    sectionPicker
                    refreshButton
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if model.isLoading && model.payload == nil {
                NativeEmptyState(title: "Loading public status", message: "Retrieving the latest verified checks and service history.")
            } else if model.payload == nil, model.selectedIncident != nil {
                incidents(.empty)
            } else if let error = model.errorMessage, model.payload == nil {
                NativeEmptyState(title: "Status unavailable", message: error)
                Button("Try again") { Task { await model.refresh() } }
            } else if let payload = model.payload {
                if let error = model.errorMessage {
                    NativeNotice(message: "Refresh failed. Showing the last results. \(error)")
                }
                switch section {
                case .overview:
                    overview(payload)
                case .incidents:
                    incidents(payload)
                case .history:
                    history(payload)
                }
            } else {
                NativeEmptyState(title: "No status data", message: "No public status snapshot is available yet.")
            }
        }
        .task(id: incidentID) {
            if let incidentID {
                await model.loadIncident(id: incidentID)
            } else {
                await model.refresh()
            }
            await model.pollWhileVisible()
        }
        .onChange(of: selectedSection, initial: true) { _, value in
            section = Self.section(for: value, incidentID: incidentID)
        }
    }

    private var sectionPicker: some View {
        Picker("Status view", selection: $section) {
            ForEach(PublicStatusSection.allCases) { item in
                Text(LocalizedStringKey(item.rawValue)).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 360)
    }

    private var refreshButton: some View {
        Button {
            Task { await model.refreshCurrentScope() }
        } label: {
            Label("Refresh", systemImage: "arrow.clockwise")
        }
        .buttonStyle(.bordered)
        .disabled(model.isLoading)
    }

    private static func section(for value: String?, incidentID: String?) -> PublicStatusSection {
        if incidentID?.isEmpty == false || value?.lowercased() == "incidents" { return .incidents }
        if value?.lowercased() == "history" || value?.lowercased() == "daily-history" { return .history }
        return .overview
    }

    @ViewBuilder private func overview(_ payload: PublicStatusPayload) -> some View {
        NativeGroupPanel(title: "Overall service status", subtitle: statusDescription(payload)) {
            HStack(spacing: 12) {
                Image(systemName: statusSymbol(payload.overall))
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(statusColor(payload.overall))
                VStack(alignment: .leading, spacing: 3) {
                    Text(statusLabel(payload.overall))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.text)
                    Text(LocalizedStringKey(payload.monitoring == "unavailable" ? "Showing the last received results" : "Public monitoring feed"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                }
                Spacer(minLength: 8)
                if model.isLoading { ProgressView().controlSize(.small) }
            }
            Text(payload.lastVerifiedAt.map { "Last verified \(formatDateText($0, fallback: $0))" } ?? "No verified snapshot is available yet.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.textSecondary)
                .textSelection(.enabled)
        }

        if payload.checks.isEmpty {
            NativeEmptyState(title: "No service checks", message: "The public status feed has no current checks.")
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(payload.checks) { check in
                    NativeGroupPanel(title: check.checkName, subtitle: check.displayService, fillsAvailableWidth: true) {
                        HStack {
                            Label(statusLabel(check.status), systemImage: statusSymbol(check.status))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(statusColor(check.status))
                            Spacer()
                            Text(check.latencyMilliseconds.map { "\(Int($0.rounded())) ms" } ?? "Latency unavailable")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(theme.textSecondary)
                        }
                        Text(check.message.flatMap { $0.isEmpty ? nil : $0 } ?? "No additional check message.")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.textSecondary)
                            .textSelection(.enabled)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(formatDateText(check.checkedAt, fallback: "Not verified"))
                                .lineLimit(2)
                                .textSelection(.enabled)
                        }
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.textTertiary)
                        statusTimeline(for: check, in: payload)
                    }
                }
            }
        }
    }

    @ViewBuilder private func statusTimeline(for check: PublicStatusCheck, in payload: PublicStatusPayload) -> some View {
        let days = PublicStatusTimeline.days(for: check, in: payload)
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("90-day history")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                Spacer(minLength: 4)
                Text("\(check.uptime90Days ?? check.uptime30Days ?? "Unverified") uptime")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            HStack(spacing: 1) {
                ForEach(days) { day in
                    if let incident = day.incident {
                        Button {
                            section = .incidents
                            Task { await model.selectIncident(incident) }
                        } label: {
                            timelineBar(for: day)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(timelineLabel(for: day, hasIncident: true))
                        .help(timelineLabel(for: day, hasIncident: true))
                    } else {
                        timelineBar(for: day)
                            .accessibilityLabel(timelineLabel(for: day, hasIncident: false))
                    }
                }
            }
            .frame(height: 28)
            HStack {
                Text("90 days ago")
                Spacer(minLength: 4)
                Text("Today")
            }
            .font(.system(size: 8, weight: .medium))
            .foregroundStyle(theme.textTertiary)
        }
        .padding(.top, 2)
        .accessibilityElement(children: .contain)
    }

    private func timelineBar(for day: PublicStatusTimelineDay) -> some View {
        RoundedRectangle(cornerRadius: 1, style: .continuous)
            .fill(timelineFill(for: day))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
    }

    private func timelineFill(for day: PublicStatusTimelineDay) -> LinearGradient {
        guard let healthy = day.healthyFraction, let healthyAndDegraded = day.healthyAndDegradedFraction else {
            let color: Color
            switch day.displayStatus.lowercased() {
            case "up", "normal": color = theme.green
            case "degraded", "investigating": color = theme.accent
            case "down", "outage": color = theme.danger
            default: color = theme.textTertiary.opacity(0.6)
            }
            return LinearGradient(colors: [color], startPoint: .top, endPoint: .bottom)
        }
        let healthyBoundary = 1 - min(max(healthy, 0), 1)
        let dangerBoundary = 1 - min(max(healthyAndDegraded, healthy), 1)
        return LinearGradient(stops: [
            .init(color: theme.danger, location: 0),
            .init(color: theme.accent, location: dangerBoundary),
            .init(color: theme.green, location: healthyBoundary),
            .init(color: theme.green, location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }

    private func timelineLabel(for day: PublicStatusTimelineDay, hasIncident: Bool) -> String {
        let date = formatDateText(day.date, fallback: day.date)
        let status = statusLabel(day.displayStatus)
        if hasIncident { return "\(date): \(status). View incident details." }
        return "\(date): \(status). No linked incident details."
    }

    @ViewBuilder private func incidents(_ payload: PublicStatusPayload) -> some View {
        if let incident = model.selectedIncident {
            NativeGroupPanel(title: incident.title, subtitle: "\(incident.displayService) · \(incident.checkName)") {
                Button {
                    Task { await model.clearSelectedIncident() }
                } label: { Label("All incidents", systemImage: "chevron.left") }
                .buttonStyle(.plain)
                Label("\(incident.impact) · \(incident.status.capitalized)", systemImage: statusSymbol(incident.status == "resolved" ? "up" : "degraded"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(statusColor(incident.status == "resolved" ? "up" : "degraded"))
                Text(incident.summary).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.textSecondary).textSelection(.enabled)
                Text("Started: \(formatDateText(incident.startedAt, fallback: incident.startedAt))\nResolved: \(formatDateText(incident.resolvedAt, fallback: "Still open"))\nCause: \(incident.cause ?? "Not provided")")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(theme.textTertiary).textSelection(.enabled)
                if let error = model.incidentError { NativeNotice(message: "Could not load incident details: \(error)") }
                if model.isLoadingIncident { ProgressView("Loading incident details…").controlSize(.small) }
                if incident.updates.isEmpty {
                    Text("No incident updates are available.").font(.system(size: 11, weight: .medium)).foregroundStyle(theme.textTertiary)
                } else {
                    ForEach(incident.updates) { update in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(update.status) · \(formatDateText(update.at, fallback: update.at))").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.textTertiary)
                            Text(update.message).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.textSecondary).textSelection(.enabled)
                            if let evidence = update.evidence, !evidence.isEmpty {
                                Text(evidence).font(.system(size: 11, weight: .regular)).foregroundStyle(theme.textTertiary).textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        } else if payload.incidents.isEmpty {
            NativeEmptyState(title: "No incidents", message: "No incidents are reported in the available status data.")
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                ForEach(payload.incidents) { incident in
                    NativeGroupPanel(title: incident.title, subtitle: "\(incident.displayService) · \(incident.impact) · \(incident.status.capitalized)") {
                        Text(incident.summary).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.textSecondary).lineLimit(4).textSelection(.enabled)
                        Text("Started \(formatDateText(incident.startedAt, fallback: incident.startedAt)) · \(formatDateText(incident.resolvedAt, fallback: "Ongoing"))")
                            .font(.system(size: 10, weight: .medium)).foregroundStyle(theme.textTertiary)
                        Button {
                            Task { await model.selectIncident(incident) }
                        } label: {
                            Label(model.isLoadingIncident && model.selectedIncident?.id == incident.id ? "Loading details" : "View details", systemImage: "arrow.right")
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    @ViewBuilder private func history(_ payload: PublicStatusPayload) -> some View {
        if payload.historyAvailable == false {
            NativeNotice(message: "Daily history is temporarily unavailable. The current checks remain available.")
        }
        if payload.history.isEmpty {
            NativeEmptyState(title: "No daily history", message: "Daily check history has not been published in the available snapshot.")
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                ForEach(payload.history) { day in
                    NativeGroupPanel(title: day.checkName, subtitle: "\(day.displayService) · \(formatDateText(day.date, fallback: day.date))") {
                        Label(statusLabel(day.status), systemImage: statusSymbol(day.status))
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(statusColor(day.status))
                        Text("Samples: \(day.samples.map { String($0) } ?? "—") · Healthy: \(day.healthySamples.map { String($0) } ?? "—") · Degraded: \(day.degradedSamples.map { String($0) } ?? "—") · Failed: \(day.failedSamples.map { String($0) } ?? "—")")
                            .font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(theme.textSecondary)
                            .textSelection(.enabled)
                        Text(day.incidentIDs.isEmpty ? "No linked incidents" : "Linked incidents: \(day.incidentIDs.count)")
                            .font(.system(size: 10, weight: .medium)).foregroundStyle(theme.textTertiary).textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func statusDescription(_ payload: PublicStatusPayload) -> String {
        payload.lastVerifiedAt.map { "Public monitoring · last verified \(formatDateText($0, fallback: $0))" } ?? "Public monitoring snapshot"
    }

    private func statusLabel(_ value: String) -> String {
        switch value.lowercased() {
        case "up", "normal": return "Normal"
        case "degraded", "investigating": return value == "investigating" ? "Investigating" : "Degraded"
        case "down", "outage": return "Down"
        default: return "Unverified"
        }
    }

    private func statusSymbol(_ value: String) -> String {
        switch value.lowercased() {
        case "up", "normal", "resolved": return "checkmark.circle.fill"
        case "degraded", "investigating": return "exclamationmark.triangle.fill"
        case "down", "outage": return "xmark.circle.fill"
        default: return "questionmark.circle"
        }
    }

    private func statusColor(_ value: String) -> Color {
        switch value.lowercased() {
        case "up", "normal", "resolved": return theme.green
        case "degraded", "investigating": return theme.accent
        case "down", "outage": return theme.danger
        default: return theme.textTertiary
        }
    }
}
