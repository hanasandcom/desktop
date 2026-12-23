import SwiftUI
import Foundation

struct HostsNativePanel: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    @State private var detailHostID: HostOverviewEnvelope.Host.ID?
    @State private var consoleHost: HostOverviewEnvelope.Host?
    @State private var initialConsoleHostID: String?
    @State private var usage: [String: VMUsage] = [:]
    @State private var usageScope = ""
    @State private var isSearchPresented = false
    @State private var searchText = ""

    init(initialConsoleHostID: String? = nil) {
        _initialConsoleHostID = State(initialValue: initialConsoleHostID)
    }

    private let columns = [GridItem(.adaptive(minimum: 310), spacing: 16, alignment: .top)]

    private var matchingHosts: [HostOverviewEnvelope.Host] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return model.hostOverview?.hosts ?? [] }
        return (model.hostOverview?.hosts ?? []).filter {
            "\($0.name) \($0.id.rawValue) \($0.address) \($0.username) \($0.hostname ?? "") \($0.operatingSystem ?? "")"
                .localizedCaseInsensitiveContains(query)
        }
    }

    private var matchingVMs: [DashboardVM] {
        let items = model.infrastructureVMInventory ?? []
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter {
            "\($0.name) \($0.ipv4 ?? "") \($0.owner ?? "") \($0.createdBy ?? "") \($0.accessUsers?.joined(separator: " ") ?? "") \($0.imageOS ?? "") \($0.imageVersion ?? "") \($0.type ?? "") \($0.architecture ?? "") \($0.description ?? "")"
                .localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        Group {
            if model.hostOverviewIdentity != model.infrastructureIdentity && model.hostOverview != nil {
                ProgressView("Loading hosts…")
            } else if let consoleHost, let hosts = model.hostOverview?.hosts {
                HostConsoleView(host: consoleHost,
                                hosts: hosts,
                                apiBaseURL: model.settings.apiBaseURL,
                                userID: model.userIDForRequests,
                                token: model.authTokenForRequests,
                                isImpersonating: !model.settings.impersonationToken.isEmpty || !model.settings.impersonatingUserID.isEmpty,
                                onBack: { self.consoleHost = nil })
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if let detailHostID, let host = model.hostOverview?.hosts.first(where: { $0.id == detailHostID }) {
                HostInfrastructureDetail(host: host, onBack: { self.detailHostID = nil }, onConsole: { consoleHost = host })
                    .id(host.id)
            } else {
                infrastructureContent
            }
        }
        .onChange(of: model.infrastructureIdentity) { _, _ in
            detailHostID = nil
            consoleHost = nil
            Task {
                async let hosts: Void = model.loadHostOverview()
                await model.loadInfrastructureVMInventory()
                _ = await hosts
            }
        }
        .task(id: model.hostOverview?.hosts.map { $0.id.rawValue }.joined(separator: ",") ?? "") {
            guard let initialConsoleHostID,
                  let host = model.hostOverview?.hosts.first(where: { $0.id.rawValue == initialConsoleHostID }) else { return }
            consoleHost = host
            self.initialConsoleHostID = nil
        }
    }

    private var infrastructureContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                Text("Infrastructure")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(theme.text)
                Spacer()
                Button { isSearchPresented.toggle() } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                        .frame(width: 38, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Search servers and VMs")
                .accessibilityLabel("Search servers and VMs")
                .popover(isPresented: $isSearchPresented, arrowEdge: .top) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(theme.textSecondary)
                        TextField("Name, IP, SSH user, hostname, OS", text: $searchText)
                            .textFieldStyle(.plain)
                            .frame(minWidth: 260)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain)
                                .help("Clear search")
                        }
                    }
                    .padding(12)
                    .frame(width: 360)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("Servers").font(.system(size: 19, weight: .semibold)).foregroundStyle(theme.text)
                if model.hostOverview != nil {
                    if matchingHosts.isEmpty {
                        Text(LocalizedStringKey(searchText.isEmpty ? "No servers available." : "No servers match your search."))
                            .font(.system(size: 13)).foregroundStyle(theme.textSecondary)
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                            ForEach(matchingHosts) { host in hostCard(host) }
                        }
                    }
                    if model.isLoadingHostOverview {
                        ProgressView().controlSize(.small)
                    } else if model.hostOverviewStatus.hasPrefix("Could not load hosts:") {
                        Text(model.hostOverviewStatus).font(.system(size: 12)).foregroundStyle(theme.danger)
                    }
                } else if model.isLoadingHostOverview {
                    ProgressView("Loading…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .multilineTextAlignment(.center)
                } else {
                    NativeEmptyState(title: "Servers unavailable", message: model.hostOverviewStatus)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("VMs").font(.system(size: 19, weight: .semibold)).foregroundStyle(theme.text)
                if model.infrastructureVMInventoryIdentity != model.infrastructureIdentity && model.infrastructureVMInventory != nil {
                    ProgressView("Loading VMs…")
                } else if model.infrastructureVMInventory != nil {
                    if matchingVMs.isEmpty {
                        if !searchText.isEmpty {
                            Text("No VMs match your search.")
                                .font(.system(size: 13)).foregroundStyle(theme.textSecondary)
                        } else if model.infrastructureOtherWorkspaceVMCounts.isEmpty {
                            Text("No VMs.")
                                .font(.system(size: 13)).foregroundStyle(theme.textSecondary)
                        } else {
                            HStack(spacing: 0) {
                                Text("No VMs (")
                                Menu {
                                    ForEach(model.infrastructureOtherWorkspaceVMCounts) { workspace in
                                        Text("\(workspace.workspaceName) · \(workspace.count.map(String.init) ?? "Unavailable")")
                                    }
                                } label: {
                                    let counts = model.infrastructureOtherWorkspaceVMCounts.compactMap(\.count)
                                    let allCountsLoaded = counts.count == model.infrastructureOtherWorkspaceVMCounts.count
                                    Text(allCountsLoaded ? "\(counts.reduce(0, +)) in other workspaces" : "VM counts unavailable")
                                }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                                Text(")")
                            }
                            .font(.system(size: 13)).foregroundStyle(theme.textSecondary)
                        }
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                            ForEach(matchingVMs) { vm in
                                Button { model.openNativeDashboard(path: "/vms", label: "VMs", detailID: vm.name) } label: {
                                    vmCard(vm)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .task(id: model.infrastructureIdentity) { await refreshUsage() }
                    }
                    if model.isLoadingInfrastructureVMInventory { ProgressView().controlSize(.small) }
                } else if model.isLoadingInfrastructureVMInventory {
                    ProgressView("Loading…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .multilineTextAlignment(.center)
                } else {
                    NativeEmptyState(title: "VMs unavailable", message: model.infrastructureVMInventoryStatus)
                }
            }
        }
    }

    @MainActor private func refreshUsage() async {
        let scope = model.infrastructureIdentity
        let url = model.settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("vm/metrics")
        while !Task.isCancelled && scope == model.infrastructureIdentity {
            let samples: [VMUsage]? = try? await model.requestJSON(url, authenticated: true)
            guard !Task.isCancelled, scope == model.infrastructureIdentity else { return }
            let names = Set((model.infrastructureVMInventory ?? []).map(\.name))
            if let samples {
                usage = Dictionary(samples.filter { names.contains($0.name) }.map { ($0.name, $0) },
                                   uniquingKeysWith: { first, _ in first })
                usageScope = scope
            }
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
        }
    }

    private func vmCard(_ vm: DashboardVM) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(vm.name).font(.system(size: 20, weight: .bold)).foregroundStyle(theme.text)
                    .lineLimit(1).truncationMode(.middle).help(vm.name)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").foregroundStyle(theme.textSecondary)
            }
            VMResourceSummary(vm: vm, usage: usageScope == model.infrastructureIdentity ? usage[vm.name] : nil, showsUsage: true)
            let operatingSystem = [vm.imageOS, vm.imageVersion].compactMap { $0 }.joined(separator: " ")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                vmDetail(label: "Address", value: vm.ipv4?.isEmpty == false ? vm.ipv4! : "Not reported")
                vmDetail(label: "Operating system", value: operatingSystem.isEmpty ? "Not reported" : operatingSystem)
                vmDetail(label: "Hostname", value: vm.name)
                vmDetail(label: "Access users", value: vm.accessUsers?.isEmpty == false ? vm.accessUsers!.joined(separator: ", ") : vm.ownerLabel)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(theme.divider, lineWidth: 1))
    }

    private func hostCard(_ host: HostOverviewEnvelope.Host) -> some View {
        let canOpenConsole = hostConsoleMayOpen(
            hasAuth: model.hasHanasandAuth,
            isImpersonating: !model.settings.impersonationToken.isEmpty || !model.settings.impersonatingUserID.isEmpty,
            userID: model.userIDForRequests,
            token: model.authTokenForRequests
        )
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Text(host.name).font(.system(size: 20, weight: .bold)).foregroundStyle(theme.text)
                Spacer(minLength: 4)
                Button { consoleHost = host } label: { hostActionIcon("terminal", label: "Open \(host.name) console") }
                    .buttonStyle(.plain)
                    .disabled(!canOpenConsole)
                Button { toggleSSHUsers(for: host) } label: {
                    hostActionIcon(model.expandedHostID == host.id.rawValue ? "key.fill" : "key", label: "Show SSH users for \(host.name)")
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                Circle().fill(statusColor(host.status)).frame(width: 9, height: 9)
                Text(statusLabel(host.status)).font(.system(size: 15)).foregroundStyle(theme.textSecondary)
            }
            Rectangle().fill(theme.divider).frame(height: 1)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 16) {
                hostDetail(label: "Address", value: host.address.isEmpty ? "Not reported" : host.address)
                hostDetail(label: "SSH user", value: host.username.isEmpty ? "Not reported" : host.username)
                hostDetail(label: "Hostname", value: host.hostname?.isEmpty == false ? host.hostname! : "Not reported")
                hostDetail(label: "Operating system", value: host.operatingSystem?.isEmpty == false ? host.operatingSystem! : "Not reported")
            }
            if model.expandedHostID == host.id.rawValue {
                Rectangle().fill(theme.divider).frame(height: 1)
                Text("Users with SSH keys").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.text)
                if model.hostOverview?.users.isEmpty != false {
                    Text("No SSH keys reported").font(.system(size: 13)).foregroundStyle(theme.textSecondary)
                } else {
                    ForEach(model.hostOverview?.users ?? []) { user in
                        HStack(spacing: 8) {
                            Text(user.name).foregroundStyle(theme.text)
                            Text("@\(user.username)").foregroundStyle(theme.textSecondary)
                            Spacer()
                            Text(user.keyCount.map { "\($0) \($0 == 1 ? "key" : "keys")" } ?? "Key count not reported")
                                .font(.system(size: 12)).foregroundStyle(theme.textSecondary)
                        }
                        .font(.system(size: 13))
                        .padding(.vertical, 6)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(theme.divider, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { detailHostID = host.id }
        .accessibilityAction(named: "Open host details") { detailHostID = host.id }
    }

    private func toggleSSHUsers(for host: HostOverviewEnvelope.Host) {
        model.expandedHostID = model.expandedHostID == host.id.rawValue ? "" : host.id.rawValue
    }

    private func hostActionIcon(_ symbol: String, label: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(theme.textSecondary)
            .frame(width: 40, height: 40)
            .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .help(LocalizedStringKey(label))
            .accessibilityLabel(label)
    }

    private func vmDetail(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(label)).font(.system(size: 13)).foregroundStyle(theme.textSecondary)
            Text(verbatim: value).font(.system(size: 15, weight: .medium)).foregroundStyle(theme.text)
                .truncationMode(.middle).help(value).textSelection(.enabled)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hostDetail(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(label)).font(.system(size: 13)).foregroundStyle(theme.textSecondary)
            Text(value).font(.system(size: 15, weight: .medium)).foregroundStyle(theme.text).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func metadata(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(LocalizedStringKey(label)).foregroundStyle(theme.textSecondary)
            Spacer()
            Text(value).foregroundStyle(theme.text)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .font(.system(size: 12))
    }

    private func statusLabel(_ status: HostAvailability) -> String {
        switch status { case .online: "Online"; case .offline: "Offline"; case .unknown: "Status not reported" }
    }

    private func statusColor(_ status: HostAvailability) -> Color {
        switch status { case .online: theme.green; case .offline: theme.danger; case .unknown: theme.textSecondary }
    }
}

struct HostUpdatesNativePanel: View {
    var fixedHost: HostUpdateTarget? = nil
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme

    private let columns = [GridItem(.adaptive(minimum: 210), spacing: 10, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    if fixedHost == nil { hostPicker }
                    refreshButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    if fixedHost == nil { hostPicker }
                    refreshButton
                }
            }

            if model.isLoadingHostUpdates {
                ProgressView(model.hostUpdatesStatus)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(theme.card, in: RoundedRectangle(cornerRadius: 12))
            } else if let data = model.hostUpdates, fixedHost == nil || data.host == fixedHost {
                updateOverview(data)
                updateContents(data)
            } else {
                NativeEmptyState(title: "Update status unavailable", message: model.hostUpdatesStatus)
            }
            Text("Updates install automatically on the server. This view reports status and history; it does not install or restart packages.")
                .font(.system(size: 12))
                .foregroundStyle(theme.textSecondary)
        }
    }

    private var hostPicker: some View {
        Picker("Host", selection: $model.selectedHostUpdatesHost) {
            ForEach(HostUpdateTarget.allCases) { host in Text(host.title).tag(host) }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 300)
        .onChange(of: model.selectedHostUpdatesHost) { _, host in Task { await model.loadHostUpdateStatus(for: host) } }
    }

    private var refreshButton: some View {
        ActionButton(title: model.isLoadingHostUpdates ? "Checking…" : "Refresh", icon: "arrow.clockwise") {
            Task { await model.loadHostUpdateStatus(for: fixedHost ?? model.selectedHostUpdatesHost) }
        }
        .disabled(model.isLoadingHostUpdates)
    }

    private func updateOverview(_ data: HostUpdateEnvelope) -> some View {
        let status = data.status
        let pending = status.pending
        let securityCount = pending.filter(\.security).count
        let label = status.status == "unknown" ? "Waiting for host check-in" : status.status.capitalized
        return VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                FeatureCard(title: "Update check", value: label, icon: status.status == "failed" ? "exclamationmark.triangle" : "arrow.down.circle")
                FeatureCard(title: "Pending", value: status.status == "unknown" ? "Not reported" : "\(pending.count) packages", icon: "shippingbox")
                FeatureCard(title: "Security", value: status.status == "unknown" ? "Not reported" : "\(securityCount) packages", icon: "shield")
            }
            NativeGroupPanel(title: "\(model.selectedHostUpdatesHost.title) · Ubuntu", subtitle: "Automatic update status") {
                metadata(label: "Checked", value: formatDate(status.checkedAt))
                metadata(label: "Last installed", value: formatDate(status.lastUpdateAt))
                metadata(label: "Updated packages", value: status.lastUpdatedPackages.isEmpty ? "None reported" : status.lastUpdatedPackages.joined(separator: ", "))
                metadata(label: "Policy", value: status.policy?.nonSecurityDelayHours.map { "Security updates immediately; other updates after \($0) hours." } ?? "Not reported")
                metadata(label: "Verification", value: status.policy?.repositoryVerification ?? "Not reported")
                if let error = status.lastError, !error.isEmpty {
                    Text(error).font(.system(size: 12)).foregroundStyle(theme.danger)
                }
            }
        }
    }

    @ViewBuilder private func updateContents(_ data: HostUpdateEnvelope) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(HostUpdateView.allCases) { view in
                Button("\(view.title) · \(count(for: view, data: data))") {
                    model.selectedHostUpdatesView = view
                    model.hostUpdatesSearch = ""
                    model.visibleHostUpdateLimit = 30
                }
                .buttonStyle(.borderedProminent)
                .tint(model.selectedHostUpdatesView == view ? theme.accent : theme.card)
                .frame(maxWidth: .infinity)
            }
        }

        NativeGroupPanel(title: model.selectedHostUpdatesView.title, subtitle: "Status reported by the host") {
            SearchFieldRow(placeholder: "Filter packages or status", text: $model.hostUpdatesSearch)
            switch model.selectedHostUpdatesView {
            case .pending:
                let items = model.filteredHostUpdatePackages
                if items.isEmpty { emptyResult(label: "pending packages") }
                ForEach(items.prefix(model.visibleHostUpdateLimit)) { item in packageRow(item, delay: data.status.policy?.nonSecurityDelayHours) }
                if items.count > model.visibleHostUpdateLimit { showMore }
            case .installed:
                let items = model.filteredHostInstalledPackages
                if items.isEmpty { emptyResult(label: "installed packages") }
                ForEach(items.prefix(model.visibleHostUpdateLimit)) { item in
                    HStack { Text(item.name).fontWeight(.semibold); Spacer(); (item.version.isEmpty ? Text("Version not reported") : Text(item.version)).foregroundStyle(theme.textSecondary) }
                        .font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                }
                if items.count > model.visibleHostUpdateLimit { showMore }
            case .history:
                let items = model.filteredHostUpdateHistory
                if items.isEmpty { emptyResult(label: "update history") }
                ForEach(items.prefix(model.visibleHostUpdateLimit)) { item in historyRow(item) }
                if items.count > model.visibleHostUpdateLimit { showMore }
            }
        }
    }

    private func packageRow(_ item: HostUpdateEnvelope.Status.Package, delay: Int?) -> some View {
        let age = hostUpdateAgeHours(firstSeen: item.reportedAt, delayHours: delay)
        let timing = item.security ? "Security · immediate policy" : age.map { $0 >= (delay ?? 0) ? "Ready under reported policy" : "\($0) of \(delay ?? 0) hours elapsed" } ?? "Waiting for reported timing"
        return VStack(alignment: .leading, spacing: 4) {
            HStack { Text(item.name).fontWeight(.semibold); Spacer(); Text(LocalizedStringKey(item.security ? "Security" : "Regular")).foregroundStyle(item.security ? theme.danger : theme.textSecondary) }
            (item.version.isEmpty ? Text("Version not reported") : Text(item.version)).foregroundStyle(theme.textSecondary)
            Text(timing).foregroundStyle(theme.textSecondary)
            if !item.repository.isEmpty || !item.origin.isEmpty { Text([item.repository, item.origin].filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(theme.textSecondary) }
        }
        .font(.system(size: 12, design: .monospaced))
        .textSelection(.enabled)
    }

    private func historyRow(_ item: HostUpdateEnvelope.HistoryEntry) -> some View {
        let text = item.error?.isEmpty == false ? (item.error ?? "Update failed") : item.status.capitalized
        return VStack(alignment: .leading, spacing: 4) {
            HStack { (item.isToday ? Text("Today") : Text(formatDate(item.occurredAt))).foregroundStyle(theme.textSecondary); Spacer(); Text(text).fontWeight(.semibold).foregroundStyle(item.status == "failed" || item.error?.isEmpty == false ? theme.danger : theme.text) }
            (item.packages.isEmpty ? Text(LocalizedStringKey(item.isToday ? "Nothing installed yet." : "No packages installed.")) : Text(item.packages.joined(separator: ", ")))
                .font(.system(size: 12)).foregroundStyle(theme.textSecondary).textSelection(.enabled)
        }
    }

    private var showMore: some View {
        ActionButton(title: "Show 30 more", icon: "plus") { model.visibleHostUpdateLimit += 30 }
    }

    private func emptyResult(label: String) -> some View {
        NativeEmptyState(title: "No matching \(label)", message: model.hostUpdatesSearch.isEmpty ? "The host did not report any \(label)." : "Try a different search.")
    }

    private func count(for view: HostUpdateView, data: HostUpdateEnvelope) -> Int {
        switch view { case .pending: data.status.pending.count; case .history: data.history.count; case .installed: data.status.installed.count }
    }

    private func metadata(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(LocalizedStringKey(label)).foregroundStyle(theme.textSecondary)
            Spacer()
            Text(value).foregroundStyle(theme.text).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .font(.system(size: 12))
    }

    private func formatDate(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "Not reported" }
        if let date = ISO8601DateFormatter().date(from: value) { return date.formatted(date: .abbreviated, time: .shortened) }
        if let seconds = Double(value) { return Date(timeIntervalSince1970: seconds).formatted(date: .abbreviated, time: .shortened) }
        return value
    }
}
