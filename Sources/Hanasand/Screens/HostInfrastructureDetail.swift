import SwiftUI

private struct HostTelemetry: Decodable {
    struct Peers: Decodable { let ovhcloud: Sample? }
    struct Usage: Decodable {
        let name, path: String?
        let usedPercent: Double?
    }
    struct Sensor: Decodable {
        let label, unit: String?
        let value: Double?
    }
    struct Sample: Decodable {
        let sampledAt: String?
        let cpuPercent, memoryPercent: Double?
        let storage, gpus: [Usage]?
        let storageTargets: [String: Usage]?
        let temperatures, power: [Sensor]?
    }
    let host: Sample?
    let hosts: Peers?
}

struct HostInfrastructureDetail: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    let host: HostOverviewEnvelope.Host
    let onBack: () -> Void
    let onConsole: () -> Void
    private enum Tab: String, CaseIterable {
        case overview = "Overview", details = "Details", metrics = "Metrics", updates = "Updates", access = "Access"
    }
    @State private var tab = Tab.overview
    @State private var sample: HostTelemetry.Sample?
    @State private var impact: AIHostPowerImpactEnvelope?
    @State private var refreshing = false
    @State private var submitting = false
    @State private var notice = ""
    @State private var keyToDelete: ProfileSshKey?

    private var updateHost: HostUpdateTarget { host.id == .ovh ? .ovhcloud : .inspur }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button(action: onBack) { Label("Infrastructure", systemImage: "chevron.left") }.buttonStyle(.plain)
            HStack {
                Text(host.name).font(.title.bold())
                Text(host.status.rawValue.capitalized).foregroundStyle(theme.textSecondary)
                Spacer()
                if refreshing { ProgressView().controlSize(.small) }
                else {
                    Button {
                        Task {
                            await refresh()
                            await model.loadHostOverview()
                            if tab == .updates { await model.loadHostUpdateStatus(for: updateHost) }
                            if tab == .access { await model.loadProfileSecurityData() }
                        }
                    } label: { Image(systemName: "arrow.clockwise") }
                    .help("Refresh host")
                }
            }
            HStack {
                Picker("Host section", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
                ActionButton(title: "Console", icon: "terminal", action: onConsole)
                    .disabled(!model.hasHanasandAuth || model.isProfileIdentityImpersonating)
            }
            if !notice.isEmpty { Text(LocalizedStringKey(notice)).foregroundStyle(theme.textSecondary) }
            switch tab {
            case .overview:
                NativeGroupPanel(title: "Workloads", subtitle: host.hostname ?? host.name) {
                    usage
                    if let impact {
                        LabeledContent("Running VMs", value: String(impact.runningVmCount))
                        LabeledContent("Running services", value: String(impact.runningServiceCount))
                        if impact.unverifiedVmCount > 0 {
                            Text("Unable to verify \(impact.unverifiedVmCount) VMs. Refresh before managing power.")
                        }
                    } else if !refreshing { Text("Workload check unavailable.") }
                    HStack {
                        ActionButton(title: "Restart", icon: "restart") { power("reboot") }
                        ActionButton(title: "Shut down", icon: "power", tone: .danger) { power("poweroff") }
                        if submitting { ProgressView().controlSize(.small) }
                    }
                    .disabled(submitting || refreshing || model.isProfileIdentityImpersonating ||
                              impact?.hostStatus != "online" || impact?.unverifiedVmCount != 0)
                }
            case .details:
                NativeGroupPanel(title: "Connection", subtitle: host.name) {
                    LabeledContent("Address", value: host.address)
                    LabeledContent("Hostname", value: host.hostname ?? "Unavailable")
                    LabeledContent("SSH user", value: host.username)
                    LabeledContent("Operating system", value: host.operatingSystem ?? "Unavailable")
                }.textSelection(.enabled)
            case .metrics:
                telemetry
            case .updates:
                HostUpdatesNativePanel(fixedHost: updateHost).task { await model.loadHostUpdateStatus(for: updateHost) }
            case .access:
                access.task { await model.loadProfileSecurityData() }
            }
        }
        .task { await refresh() }
    }

    private func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        let scope = model.infrastructureIdentity
        let base = model.settings.apiBaseURL.normalizedBaseURL
        async let metrics: HostTelemetry? = try? model.requestJSON(base.appendingAPIPath("metrics"), authenticated: true)
        let info: AIHostPowerImpactEnvelope? = try? await model.requestJSON(
            base.appendingAPIPath("host-overview/\(host.id.rawValue)"), authenticated: true
        )
        let report = await metrics
        guard !Task.isCancelled, scope == model.infrastructureIdentity else { return }
        sample = host.id == .inspur ? report?.host : report?.hosts?.ovhcloud
        impact = info?.host == host.id.rawValue ? info : nil
    }

    private func power(_ action: String) {
        guard !submitting else { return }
        submitting = true
        notice = ""
        Task {
            defer { submitting = false }
            do {
                notice = try await model.requestAIHostPower(hostID: host.id.rawValue, displayName: host.name, action: action)
                await model.loadHostOverview()
            } catch { notice = error.localizedDescription }
            await refresh()
        }
    }

    private func percent(_ value: Double?) -> String {
        value.map { String(format: "%.1f%%", $0) } ?? "Unavailable"
    }

    private var usage: some View {
        HStack {
            FeatureCard(title: "CPU", value: percent(sample?.cpuPercent), icon: "cpu")
            FeatureCard(title: "Memory", value: percent(sample?.memoryPercent), icon: "memorychip")
        }
    }

    @ViewBuilder private var telemetry: some View {
        if let sample {
            NativeGroupPanel(title: "Metrics", subtitle: formatDateText(sample.sampledAt, fallback: "Latest sample")) {
                usage
                let targets = (sample.storageTargets ?? [:]).sorted { $0.key < $1.key }
                let devices = (sample.storage ?? []) + targets.map(\.value) + (sample.gpus ?? [])
                ForEach(Array(devices.enumerated()), id: \.offset) { _, device in
                    LabeledContent(device.name ?? device.path ?? "Usage", value: percent(device.usedPercent))
                }
                let sensors = (sample.temperatures ?? []) + (sample.power ?? [])
                ForEach(Array(sensors.enumerated()), id: \.offset) { _, sensor in
                    LabeledContent(sensor.label ?? "Sensor", value: sensor.value.map { "\($0) \(sensor.unit ?? "")" } ?? "Unavailable")
                }
            }
        } else if !refreshing { Text("Telemetry unavailable.") }
    }

    private var access: some View {
        NativeGroupPanel(title: "SSH access", subtitle: host.name) {
            ForEach(model.hostOverview?.users ?? []) { user in
                LabeledContent(user.name, value: user.keyCount.map { "\($0) keys" } ?? "Unknown")
            }
            Divider()
            Text("My SSH keys").font(.headline)
            if let message = model.profileSshKeyError ?? model.profileSshKeyLoadError ?? model.profileSshKeyNotice {
                Text(message)
            }
            ForEach(model.profileSshKeys) { key in
                HStack {
                    Text(key.name)
                    Text(key.fingerprint).foregroundStyle(theme.textSecondary).textSelection(.enabled)
                    Spacer()
                    Button("Remove", role: .destructive) { keyToDelete = key }
                }
            }
            TextField("Key name", text: $model.profileSshKeyName)
            TextField("SSH public key", text: $model.profileSshPublicKey)
            Button("Add SSH key") {
                Task { await model.addProfileSshKey(); await model.loadHostOverview() }
            }.disabled(model.profileSshKeyName.isEmpty || model.profileSshPublicKey.isEmpty)
        }
        .disabled(model.isLoadingNativeDashboard || model.isProfileIdentityImpersonating)
        .confirmationDialog("Remove this SSH key from your account?", isPresented: Binding(
            get: { keyToDelete != nil }, set: { if !$0 { keyToDelete = nil } }
        ), titleVisibility: .visible, presenting: keyToDelete) { key in
            Button("Remove \(key.name)", role: .destructive) {
                Task { await model.deleteProfileSshKey(key); await model.loadHostOverview() }
            }
        }
    }
}
