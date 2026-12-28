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

func nativeVMDetailSelection(_ routeVMName: String?, from items: [NativeVMInventoryItem]) -> NativeVMInventoryItem? {
    guard let routeVMName, !routeVMName.isEmpty else { return nil }
    return items.first { $0.name == routeVMName }
}

struct VMsNativePanel: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    @ObservedObject private var powerActionGate = NativeVMPowerActionGate.shared
    @State private var inventoryFilter = NativeVMInventoryFilter()
    @State private var inventorySnapshot: NativeVMInventorySnapshot?
    @State private var inventoryError = ""
    @State private var inventoryRefreshToken = 0
    @State private var inventoryLimit = 30
    @State private var isRefreshingInventory = false
    @State private var showMoreFilters = false
    private enum DetailTab: String, CaseIterable {
        case overview = "Overview", services = "Services", access = "Access", management = "Management", analytics = "Analytics"
    }
    @State private var detailTab = DetailTab.overview
    @State private var selection = Set<String>()
    @State private var pendingBatch: String?
    @State private var isRunningBatch = false
    @State private var selectedVMName: String?
    @State private var pendingPowerAction: (vm: DashboardVM, action: String)?
    @State private var detailReloadToken = 0
    @State private var selectedMetricIndex: Int?
    @State private var metricLimit = 20
    @State private var selectedDetails: NativeVMWorkspaceDetails?
    @State private var selectedMetrics: [NativeVMMetric] = []
    @State private var selectedManagement: NativeVMManagementAccess?
    @State private var detailStatus = ""
    @State private var showProvisioning = false
    @State private var provisioningResumeName: String?
    @State private var publicServiceName = ""
    @State private var publicServiceType = NativeVMPublicServiceType.minecraftJava
    @State private var publicServicePort = "25565"
    @State private var publicServiceStatus = ""
    @State private var isManagingPublicServices = false
    @State private var pendingPublicServiceCreate = false
    @State private var pendingPublicServiceRemoval: NativeVMPublicService?
    @State private var powerReviewStatus = ""

    init(initialVMID: String? = nil) {
        _selectedVMName = State(initialValue: initialVMID)
    }

    let columns = [
        GridItem(.adaptive(minimum: 280), spacing: 12, alignment: .top),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            powerActionReviewPanel
            if !powerReviewStatus.isEmpty {
                Text(LocalizedStringKey(powerReviewStatus))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !selection.isEmpty && selectedVMName == nil { selectionControls }
            if let selectedVM = nativeVMDetailSelection(selectedVMName, from: inventorySnapshot?.items ?? []) {
                vmDetails(selectedVM)
            } else {
                inventory
            }
        }
        .confirmationDialog(
            pendingPowerAction.map { "\($0.action.capitalized) \($0.vm.name)?" } ?? "Review VM action",
            isPresented: Binding(
                get: { pendingPowerAction != nil },
                set: { if !$0 { pendingPowerAction = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pendingPowerAction {
                Button("Confirm \(pendingPowerAction.action)", role: pendingPowerAction.action == "stop" ? .destructive : nil) {
                    Task {
                        await model.runVirtualMachineAction(pendingPowerAction.vm, action: pendingPowerAction.action)
                        refreshAfterAction()
                    }
                    self.pendingPowerAction = nil
                }
            }
            Button("Cancel", role: .cancel) { pendingPowerAction = nil }
        } message: {
            if let pendingPowerAction {
                Text("Send one \(pendingPowerAction.action) request for \(pendingPowerAction.vm.name). Refresh afterward to check the host state.")
            }
        }
        .confirmationDialog("Publish public service?", isPresented: $pendingPublicServiceCreate, titleVisibility: .visible) {
            Button("Publish service") {
                guard let vm = nativeVMDetailSelection(selectedVMName, from: inventorySnapshot?.items ?? []) else { return }
                Task { await createPublicService(for: vm) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Publish \(publicServiceName.isEmpty ? "this service" : publicServiceName) as \(publicServiceType.title) through the shared Hanasand gateway to guest port \(publicServicePort).")
        }
        .confirmationDialog("Remove public service?", isPresented: Binding(
            get: { pendingPublicServiceRemoval != nil },
            set: { if !$0 { pendingPublicServiceRemoval = nil } }
        ), titleVisibility: .visible) {
            if let service = pendingPublicServiceRemoval {
                Button("Remove \(service.name)", role: .destructive) {
                    guard let vm = nativeVMDetailSelection(selectedVMName, from: inventorySnapshot?.items ?? []) else { return }
                    Task { await removePublicService(service, from: vm) }
                }
            }
            Button("Cancel", role: .cancel) { pendingPublicServiceRemoval = nil }
        } message: {
            Text("This removes the current public route. The service running inside the VM is not changed.")
        }
        .modifier(VMUsageFeed(names: inventorySnapshot?.items.map(\.name) ?? []))
        .task(id: "\(inventoryScope):\(inventoryRefreshToken)") {
            await loadWorkspaceInventory()
        }
        .task(id: "\(selectedVMName ?? ""):\(detailReloadToken):\(inventoryScope)") {
            await loadSelectedVMDetails()
        }
        .onChange(of: inventoryFilter) { _, _ in inventoryLimit = 30 }
        .onChange(of: selectedVMName) { _, _ in
            detailTab = .overview
            selectedMetricIndex = nil
            metricLimit = 20
            publicServiceName = ""
            publicServiceType = .minecraftJava
            publicServicePort = "25565"
            publicServiceStatus = ""
            pendingPublicServiceCreate = false
            pendingPublicServiceRemoval = nil
        }
        .onChange(of: inventoryScope) { _, _ in
            selection.removeAll()
            pendingBatch = nil
            pendingPowerAction = nil
            selectedVMName = nil
            inventorySnapshot = nil
            inventoryError = ""
            inventoryRefreshToken += 1
        }
    }

    @ViewBuilder private var inventory: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                SearchFieldRow(placeholder: "Search VM names", text: $inventoryFilter.query)
                    .frame(minWidth: 220)
                ActionButton(title: "Create VM", icon: "plus.circle") { showProvisioning = true; provisioningResumeName = nil }
                    .disabled(model.isVisualFixture || !model.hasHanasandAuth || model.isProfileIdentityImpersonating)
                inventoryRefreshButton
            }
            VStack(alignment: .leading, spacing: 8) {
                SearchFieldRow(placeholder: "Search VM names", text: $inventoryFilter.query)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    ActionButton(title: "Create VM", icon: "plus.circle") { showProvisioning = true; provisioningResumeName = nil }
                        .disabled(model.isVisualFixture || !model.hasHanasandAuth || model.isProfileIdentityImpersonating)
                    inventoryRefreshButton
                }
            }
        }
        VMPlatformAdministrationControls()
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), alignment: .leading)], alignment: .leading, spacing: 8) {
            FilterChip(title: "Any power state", active: inventoryFilter.status == "all") { inventoryFilter.status = "all" }
            FilterChip(title: "Running", active: inventoryFilter.status == "running") { inventoryFilter.status = "running" }
            FilterChip(title: "Stopped", active: inventoryFilter.status == "stopped") { inventoryFilter.status = "stopped" }
            FilterChip(title: "All lifecycle states", active: inventoryFilter.lifecycle == "all") { inventoryFilter.lifecycle = "all" }
            FilterChip(title: "Active", active: inventoryFilter.lifecycle == "active") { inventoryFilter.lifecycle = "active" }
            FilterChip(title: "Scheduled deletion", active: inventoryFilter.lifecycle == "deleted") { inventoryFilter.lifecycle = "deleted" }
        }
        ActionButton(title: showMoreFilters ? "Hide CPU, memory, and editor filters" : "CPU, memory, and editor filters", icon: "line.3.horizontal.decrease") {
            showMoreFilters.toggle()
        }
        if showMoreFilters {
            NativeGroupPanel(title: "Filter inventory", subtitle: "Filters apply to owned and accessible VMs.") {
                LabeledContent("Minimum CPU cores") {
                    TextField("Any", text: $inventoryFilter.minimumCPU).textFieldStyle(.roundedBorder).frame(maxWidth: 160)
                }
                LabeledContent("Minimum memory (GiB)") {
                    TextField("Any", text: $inventoryFilter.minimumMemoryGiB).textFieldStyle(.roundedBorder).frame(maxWidth: 160)
                }
                LabeledContent("Editor access") {
                    TextField("Any, with, without, or exact ID", text: $inventoryFilter.editor).textFieldStyle(.roundedBorder).frame(maxWidth: 240)
                }
            }
        }

        if !inventoryError.isEmpty && model.hasHanasandAuth {
            Text(LocalizedStringKey(inventoryError)).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.danger).textSelection(.enabled)
        }
        if showProvisioning || provisioningResumeName != nil {
            VMProvisioningNativePanel(resumeName: provisioningResumeName) {
                inventoryRefreshToken += 1
            }
            ActionButton(title: "Close setup", icon: "xmark") { showProvisioning = false; provisioningResumeName = nil }
        }
        if let inventorySnapshot {
            let filtered = nativeVMFilterInventory(inventorySnapshot.items, filter: inventoryFilter)
            if !inventorySnapshot.isComplete {
                Text("Partial inventory: one source could not be loaded. Refresh for a complete result.")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(theme.accent)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                FeatureCard(title: "Loaded", value: "\(inventorySnapshot.items.count)", icon: "display.2")
                FeatureCard(title: "Running", value: "\(inventorySnapshot.items.filter { ["running", "frozen", "starting"].contains(($0.status ?? "").lowercased()) }.count)", icon: "play.circle")
                FeatureCard(title: "Stopped", value: "\(inventorySnapshot.items.filter { ["stopped", "shut off"].contains(($0.status ?? "").lowercased()) }.count)", icon: "pause.circle")
            }
            Text("\(filtered.count) matching / \(inventorySnapshot.items.count) loaded VMs")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(theme.textSecondary)
            if filtered.isEmpty {
                NativeGroupPanel(title: "No matching VMs", subtitle: "Adjust or clear the active filters.") {
                    Text("No loaded machines match these filters.").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.textSecondary)
                    ActionButton(title: "Clear filters", icon: "xmark") { inventoryFilter = NativeVMInventoryFilter() }
                }
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    ForEach(nativeVMPage(filtered, limit: inventoryLimit)) { vm in vmCard(vm).id(vm.name) }
                }
                #if DEBUG
                .preference(key: ReviewGridTarget.self, value:
                    model.isVisualFixture && model.visualFixtureScrolledVMInventory ? "codex-mouiy4" : nil)
                #endif
                if inventoryLimit < filtered.count {
                    ActionButton(title: "Show more loaded VMs", icon: "ellipsis") { inventoryLimit += 30 }
                }
            }
        } else if model.hasHanasandAuth {
            NativeEmptyState(title: isRefreshingInventory ? "Loading VM inventory" : "VM inventory unavailable", message: isRefreshingInventory ? "Reading owned and accessible machines." : "Refresh to retry the inventory request.")
        } else {
            NativeEmptyState(title: "Sign in to load VMs", message: "VM inventory requires an authenticated Hanasand session.")
        }
    }

    private func refreshAfterAction() {
        inventoryRefreshToken += 1
        detailReloadToken += 1
        Task { await model.loadInfrastructureVMInventory() }
    }

    private var selectionControls: some View {
        HStack {
            Text("\(selection.count) selected")
            ForEach(["start", "stop", "restart"], id: \.self) { action in
                Button(action.capitalized) { pendingBatch = action }
            }
            Button("Clear") { selection.removeAll() }
        }
        .disabled(isRunningBatch || model.isProfileIdentityImpersonating || powerActionGate.intent(for: powerActionScope) != nil)
        .confirmationDialog("Confirm VM action", isPresented: Binding(
            get: { pendingBatch != nil }, set: { if !$0 { pendingBatch = nil } }
        ), titleVisibility: .visible, presenting: pendingBatch) { action in
            Button("\(action.capitalized) \(selection.count) selected VMs", role: action == "stop" ? .destructive : nil) {
                let scope = inventoryScope
                let machines = inventorySnapshot?.items.filter { selection.contains($0.name) && !$0.isScheduledForDeletion } ?? []
                isRunningBatch = true
                Task {
                    defer { isRunningBatch = false }
                    for vm in machines {
                        guard scope == inventoryScope, !Task.isCancelled, !model.isProfileIdentityImpersonating,
                              powerActionGate.intent(for: powerActionScope) == nil else { break }
                        await model.runVirtualMachineAction(vm.dashboardVM, action: action)
                    }
                    guard scope == inventoryScope else { return }
                    selection.removeAll()
                    refreshAfterAction()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text(selection.sorted().joined(separator: ", ")) }
    }

    private var inventoryScope: String { model.infrastructureIdentity }

    private var powerActionScope: String {
        nativeVMPowerActionScopeKey(
            apiBaseURL: model.settings.apiBaseURL.normalizedBaseURL,
            userID: model.userIDForRequests,
            organizationID: model.selectedOrganizationID,
            isImpersonating: model.isProfileIdentityImpersonating
        )
    }

    @ViewBuilder
    private var powerActionReviewPanel: some View {
        if let intent = powerActionGate.intent(for: powerActionScope) {
            NativeGroupPanel(title: intent.phase == .submitting ? "VM action in progress" : "VM action result", subtitle: "A timeout can occur while the VM continues processing.") {
                Text("\(intent.action.capitalized) request for \(intent.vmName).")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                switch intent.phase {
                case .submitting:
                    ProgressView("Waiting for the VM service…")
                case .needsReview:
                    Text("Refresh the exact VM and its management access before acknowledging the earlier request. No second power action will be sent until then.")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    ActionButton(title: isRefreshingInventory ? "Refreshing current state…" : "Refresh and review current state", icon: "arrow.clockwise") {
                        Task { await reviewUncertainPowerAction(intent) }
                    }.disabled(isRefreshingInventory)
                case let .reviewed(currentStatus):
                    Text("Latest VM status: \(currentStatus). The earlier action remains unconfirmed.")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    ActionButton(title: "Acknowledge review", icon: "checkmark.circle") {
                        if powerActionGate.acknowledge(scope: powerActionScope, token: intent.token) {
                            powerReviewStatus = "Review acknowledged. The earlier power action remains unconfirmed."
                        }
                    }
                }
            }
        }
    }

    private var inventoryRefreshButton: some View {
        ActionButton(title: isRefreshingInventory ? "Refreshing…" : "Refresh", icon: "arrow.clockwise") {
            inventoryRefreshToken += 1
        }
        .disabled(model.isVisualFixture || isRefreshingInventory || !model.hasHanasandAuth)
    }

    private func vmHeading(_ vm: NativeVMInventoryItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            VMNameLabel(vm: vm.dashboardVM).font(.system(size: 16, weight: .black))
            if let organization = vm.organizationName ?? vm.organizationID {
                Text(verbatim: organization)
            } else {
                Text("Personal")
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(theme.textTertiary)
        .lineLimit(1)
        .textSelection(.enabled)
    }

    func vmCard(_ vm: NativeVMInventoryItem) -> some View {
        NativeGroupPanel(title: "", subtitle: "", showsTitle: false) {
            vmHeading(vm)
            Toggle("Select \(vm.name)", isOn: Binding(
                get: { selection.contains(vm.name) },
                set: { if $0 { selection.insert(vm.name) } else { selection.remove(vm.name) } }
            )).toggleStyle(.checkbox)
                .disabled(model.isVisualFixture || vm.isScheduledForDeletion || model.isProfileIdentityImpersonating || isRunningBatch)
            VMResourceSummary(vm: vm.dashboardVM)
            VMDeletionCountdown(vm: vm)
            if let description = vm.imageDescription, !description.isEmpty {
                Text(description)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                Image(systemName: "calendar")
                Text("Created \(vm.dashboardVM.createdLabel)")
                Spacer()
                Image(systemName: "clock.arrow.circlepath")
                Text("Last used \(vm.dashboardVM.lastUsedLabel)")
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(theme.textTertiary)

            let tags = [vm.type, vm.architecture, vm.ipv4].compactMap { $0 }
            if !tags.isEmpty {
                HStack(spacing: 8) {
                    ForEach(tags.prefix(4), id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 11, weight: .black))
                            .foregroundStyle(theme.textSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(theme.cardRaised)
                            .clipShape(Capsule())
                    }
                }
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                ActionButton(title: "Details", icon: "info.circle") {
                    selectedVMName = vm.name
                }.disabled(model.isVisualFixture)
                ActionButton(title: "Console", icon: "terminal") {
                    model.openNativeDashboard(path: "/vms/console", label: "VM console", detailID: vm.name)
                }.disabled(model.isVisualFixture)
            }
        }
    }

    private func reviewPowerAction(_ vm: DashboardVM, action: String) {
        guard powerActionGate.intent(for: powerActionScope) == nil else {
            powerReviewStatus = "Review and acknowledge the earlier VM action before submitting another power action."
            return
        }
        guard nativeVMActionPath(vmName: vm.name, action: action, isImpersonating: model.isProfileIdentityImpersonating) != nil else {
            return
        }
        pendingPowerAction = (vm, action)
    }

    @MainActor
    private func reviewUncertainPowerAction(_ intent: NativeVMPowerActionGate.Intent) async {
        guard intent.phase == .needsReview,
              powerActionGate.intent(for: powerActionScope)?.token == intent.token else { return }
        let capturedScope = powerActionScope
        isRefreshingInventory = true
        powerReviewStatus = "Refreshing current VM state and management access…"
        defer { isRefreshingInventory = false }

        do {
            let client = try NativeVMWorkspaceClient(
                apiBaseURL: model.settings.apiBaseURL,
                userID: model.userIDForRequests,
                token: model.authTokenForRequests,
                organizationID: model.selectedOrganizationID.isEmpty || model.selectedOrganizationID == "personal" ? nil : model.selectedOrganizationID
            )
            let snapshot = try await client.loadInventory()
            guard capturedScope == powerActionScope else { return }
            guard snapshot.isComplete else { throw NativeVMWorkspaceClientError.invalidResponse }
            guard let currentVM = snapshot.items.first(where: { $0.name.caseInsensitiveCompare(intent.vmName) == .orderedSame }) else {
                throw NativeVMWorkspaceClientError.invalidResponse
            }
            let currentManagement = try await client.loadManagement(for: currentVM.name)
            guard capturedScope == powerActionScope else { return }
            guard powerActionGate.markReviewed(
                scope: capturedScope,
                token: intent.token,
                vmName: currentVM.name,
                currentStatus: currentVM.status ?? "Status not reported",
                inventoryComplete: snapshot.isComplete,
                targetFound: true,
                managementReadSucceeded: currentManagement.vmName.caseInsensitiveCompare(intent.vmName) == .orderedSame
            ) else { throw NativeVMWorkspaceClientError.invalidResponse }

            inventorySnapshot = snapshot
            selectedVMName = currentVM.name
            selectedManagement = currentManagement
            detailReloadToken += 1
            powerReviewStatus = "Current state loaded for \(currentVM.name). Review its status above before acknowledging."
        } catch {
            guard capturedScope == powerActionScope else { return }
            powerReviewStatus = "Could not verify current VM state: \(error.localizedDescription) Refresh to try again."
        }
    }

    @ViewBuilder
    private func vmDetails(_ vm: NativeVMInventoryItem) -> some View {
        VStack(alignment: .leading, spacing: 14) {
          NativeGroupPanel(title: "", subtitle: "", showsTitle: false) {
            vmHeading(vm)
            HStack(spacing: 8) {
                VMResourceSummary(vm: vm.dashboardVM)
                Spacer()
                Button { detailTab = .analytics } label: { Image(systemName: "chart.xyaxis.line") }
                    .help("Analytics").accessibilityLabel("Analytics")
                Button { detailReloadToken += 1 } label: { Image(systemName: "arrow.clockwise") }
                    .help("Refresh details")
                Button { selectedVMName = nil } label: { Image(systemName: "xmark") }
                    .help("Close details")
            }
            VMDeletionCountdown(vm: vm)
            if !detailStatus.isEmpty {
                Text(LocalizedStringKey(detailStatus))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .textSelection(.enabled)
            }
            if let selectedManagement {
                if selectedManagement.canManage && !model.isProfileIdentityImpersonating {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                        ActionButton(title: "Start", icon: "play.circle") { reviewPowerAction(vm.dashboardVM, action: "start") }
                            .disabled(!model.hasHanasandAuth || powerActionGate.intent(for: powerActionScope) != nil)
                        ActionButton(title: "Restart", icon: "arrow.clockwise") { reviewPowerAction(vm.dashboardVM, action: "restart") }
                            .disabled(!model.hasHanasandAuth || powerActionGate.intent(for: powerActionScope) != nil)
                        ActionButton(title: "Stop", icon: "stop.circle", tone: .danger) { reviewPowerAction(vm.dashboardVM, action: "stop") }
                            .disabled(!model.hasHanasandAuth || powerActionGate.intent(for: powerActionScope) != nil)
                    }
                } else {
                    Text(model.isProfileIdentityImpersonating
                         ? "Power actions are unavailable while impersonating."
                         : "This account does not have permission to manage this VM.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.textTertiary)
                }
            }
            if detailStatus == "No stored host details were returned." && !vm.isScheduledForDeletion {
                ActionButton(title: "Resume setup", icon: "arrow.clockwise.circle") {
                    provisioningResumeName = vm.name
                    showProvisioning = false
                }.disabled(!model.hasHanasandAuth || model.isProfileIdentityImpersonating)
                Text("Resume is available only when a fresh VM details read confirms no stored setup details and your account owns the VM or has platform edit access.")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(theme.textTertiary)
            }
            Picker("Section", selection: $detailTab) {
                ForEach(DetailTab.allCases, id: \.self) { tab in Text(LocalizedStringKey(tab.rawValue)).tag(tab) }
            }.labelsHidden().pickerStyle(.segmented)
            switch detailTab {
            case .overview:
                detailRow("IP address", value: vm.ipv4 ?? "Unavailable")
                detailRow("Created", value: vm.dashboardVM.createdLabel)
                detailRow("Last used", value: vm.dashboardVM.lastUsedLabel)
                detailRow("Failover", value: vm.failoverHost ?? (vm.failoverEnabled == true ? "Enabled" : "Disabled"))
                storedDetails
            case .services:
                publicServicesSection(for: vm)
            case .management:
                VMAdministrationControls(vm: vm) { refreshAfterAction() }
            case .access:
                NativeVMAccessPanel(vm: vm, canManage: selectedManagement?.canManage == true) { refreshAfterAction() }
            case .analytics:
                metricsPanel
            }
          }
        }
    }

    @ViewBuilder private var storedDetails: some View {
        if let selectedDetails {
            Text("Stored host details").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.textSecondary)
            ForEach(Array(selectedDetails.fields.enumerated()), id: \.offset) { _, field in
                detailRow(field.0, value: field.1)
            }
            if !selectedDetails.profiles.isEmpty {
                detailRow("Profiles", value: selectedDetails.profiles.joined(separator: ", "))
            }
        }
    }

    @ViewBuilder private var metricsPanel: some View {
        if !selectedMetrics.isEmpty {
            let latestMetric = selectedMetrics[0]
            TimelineView(.periodic(from: .now, by: 1)) { context in
                if nativeVMMetricIsStale(latestMetric, now: context.date) {
                    Text("Metrics have not updated recently.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                }
            }
            Text("CPU history · oldest to newest · \(selectedMetrics.count) samples")
                .font(.system(size: 12, weight: .bold)).foregroundStyle(theme.textSecondary)
            GeometryReader { geometry in
                cpuHistoryPath(in: geometry.size)
                    .stroke(theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .accessibilityLabel("CPU metric history")
            }
            .frame(height: 100)
            Text("Latest metrics · \(formatDateText(latestMetric.recordedAt, fallback: "time unavailable")) · \(latestMetric.powerState ?? "power state unavailable")")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(theme.textSecondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(Array(latestMetric.values.enumerated()), id: \.offset) { _, field in detailRow(field.0, value: field.1) }
            }
            Text("Inspect a sample").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.textSecondary)
            LazyVStack(alignment: .leading) {
                ForEach(Array(selectedMetrics.prefix(metricLimit).enumerated()), id: \.offset) { index, sample in
                    ActionButton(
                        title: "\(selectedMetricIndex == index ? "✓ " : "")\(formatDateText(sample.recordedAt, fallback: "Sample \(index + 1)")) · CPU \(sample.values.first(where: { $0.0 == "CPU usage (%)" })?.1 ?? "unavailable")%",
                        icon: "waveform.path"
                    ) { selectedMetricIndex = selectedMetricIndex == index ? nil : index }
                    .onAppear {
                        if index + 1 == metricLimit, metricLimit < selectedMetrics.count { metricLimit += 20 }
                    }
                }
            }
            if let selectedMetricIndex, selectedMetrics.indices.contains(selectedMetricIndex) {
                let sample = selectedMetrics[selectedMetricIndex]
                Text("Sample · \(formatDateText(sample.recordedAt, fallback: "timestamp unavailable")) · \(sample.powerState ?? "power state unavailable")")
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(theme.textSecondary)
                ForEach(Array(sample.values.enumerated()), id: \.offset) { _, field in detailRow(field.0, value: field.1) }
                if let poweredOnAt = sample.poweredOnAt { detailRow("Powered on at", value: formatDateText(poweredOnAt, fallback: "Unavailable")) }
                if let poweredOffAt = sample.poweredOffAt { detailRow("Powered off at", value: formatDateText(poweredOffAt, fallback: "Unavailable")) }
            }
        } else if selectedDetails != nil {
            Text("No VM metrics were returned.")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.textTertiary)
        }
    }

    private func cpuHistoryPath(in size: CGSize) -> Path {
        var path = Path()
        for segment in nativeVMCPUHistorySegments(selectedMetrics) {
            guard let first = segment.first else { continue }
            path.move(to: CGPoint(x: first.x * Double(size.width), y: first.y * Double(size.height)))
            for point in segment.dropFirst() {
                path.addLine(to: CGPoint(x: point.x * Double(size.width), y: point.y * Double(size.height)))
            }
        }
        return path
    }

    @ViewBuilder
    private func publicServicesSection(for vm: NativeVMInventoryItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Public services")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(theme.textSecondary)
            Text("Publish a hostname through the shared HTTPS gateway. The guest port stays private; SSH and other plain TCP or UDP services need a different route.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            if let management = selectedManagement {
                if management.services.isEmpty {
                    Text("No public services are configured.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.textTertiary)
                } else {
                    ForEach(management.services) { service in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(service.hostname ?? "\(service.name) (hostname unavailable)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("\(serviceTypeLabel(service.type)) · guest port \(service.port)\(service.createdAt.map { " · created \($0)" } ?? "")")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 8) { publicServiceActions(service) }
                                VStack(alignment: .leading, spacing: 8) { publicServiceActions(service) }
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.card, in: RoundedRectangle(cornerRadius: 9))
                    }
                }
            } else {
                Text("Public service permission and inventory have not been loaded.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textTertiary)
            }

            if selectedManagement?.canManage == true, !model.isProfileIdentityImpersonating {
                NativeGroupPanel(title: "Add public service", subtitle: "Create an HTTPS gateway route for this VM") {
                    publicServiceFields
                    ActionButton(title: isManagingPublicServices ? "Updating services…" : "Add service", icon: "plus.circle") {
                        pendingPublicServiceCreate = true
                    }
                    .disabled(isManagingPublicServices || (selectedManagement?.services.count ?? 0) >= 1_000 || !publicServiceInputReady)
                    if (selectedManagement?.services.count ?? 0) >= 1_000 {
                        Text("A VM can have up to 1,000 public services.")
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(theme.textTertiary)
                    }
                }
            }
            if !publicServiceStatus.isEmpty {
                Text(LocalizedStringKey(publicServiceStatus))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(publicServiceStatus.localizedCaseInsensitiveContains("uncertain") || publicServiceStatus.localizedCaseInsensitiveContains("failed") ? theme.danger : theme.textSecondary)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var publicServiceFields: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 10, alignment: .leading)], alignment: .leading, spacing: 10) {
            TextField("Service name", text: $publicServiceName, prompt: Text("survival"))
                .textFieldStyle(.roundedBorder)
                .onChange(of: publicServiceName) { _, value in normalizePublicServiceName(value) }
            Picker("Service type", selection: $publicServiceType) {
                ForEach(NativeVMPublicServiceType.allCases) { type in
                    Text(type.title).tag(type)
                }
            }
            .pickerStyle(.menu)
            .onChange(of: publicServiceType) { _, type in publicServicePort = type.defaultPort }
            TextField("Guest port", text: $publicServicePort, prompt: Text("25565"))
                .textFieldStyle(.roundedBorder)
                .onChange(of: publicServicePort) { _, value in
                    let normalized = String(value.filter(\.isNumber).prefix(5))
                    if normalized != value { publicServicePort = normalized }
                }
        }
    }

    private func normalizePublicServiceName(_ value: String) {
        let normalized = String(value.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }.prefix(40))
        if normalized != value { publicServiceName = normalized }
    }

    @ViewBuilder
    private func publicServiceActions(_ service: NativeVMPublicService) -> some View {
        if let hostname = service.hostname {
            ActionButton(title: "Copy \(hostname):443", icon: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("\(hostname):443", forType: .string)
                publicServiceStatus = "Copied \(hostname):443."
            }
        }
        if selectedManagement?.canManage == true, !model.isProfileIdentityImpersonating {
            ActionButton(title: "Remove \(service.name)", icon: "trash", tone: .danger) {
                pendingPublicServiceRemoval = service
            }
            .disabled(isManagingPublicServices)
        }
    }

    private var publicServiceInputReady: Bool {
        let name = publicServiceName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.range(of: #"^[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])?$"#, options: .regularExpression) != nil,
              !name.hasPrefix("port-"),
              let port = Int(publicServicePort), (1...65_535).contains(port) else { return false }
        return true
    }

    private func serviceTypeLabel(_ type: String) -> String {
        switch type {
        case "http": "Website · HTTPS"
        case "tls": "TLS over TCP"
        case "minecraft-java": "Minecraft Java"
        default: type
        }
    }

    @MainActor
    private func createPublicService(for vm: NativeVMInventoryItem) async {
        pendingPublicServiceCreate = false
        guard publicServiceInputReady, !isManagingPublicServices else { return }
        await updatePublicService(for: vm) { client, authorization in
            _ = try await client.createPublicService(for: vm.name, authorization: authorization,
                                                     name: publicServiceName, type: publicServiceType.rawValue,
                                                     port: Int(publicServicePort) ?? 0)
            publicServiceName = ""
            return "Public service added. Refresh the route before relying on it."
        }
    }

    @MainActor
    private func removePublicService(_ service: NativeVMPublicService, from vm: NativeVMInventoryItem) async {
        pendingPublicServiceRemoval = nil
        guard !isManagingPublicServices else { return }
        await updatePublicService(for: vm) { client, authorization in
            try await client.removePublicService(for: vm.name, authorization: authorization, serviceID: service.id)
            return "Public service \(service.name) removed. The application inside the VM was not changed."
        }
    }

    @MainActor
    private func updatePublicService(
        for vm: NativeVMInventoryItem,
        operation: (NativeVMWorkspaceClient, NativeVMManagementAccess) async throws -> String
    ) async {
        let capturedScope = inventoryScope
        isManagingPublicServices = true
        defer { isManagingPublicServices = false }
        do {
            let client = try makeWorkspaceClient()
            let fresh = try await client.loadManagement(for: vm.name)
            guard capturedScope == inventoryScope, selectedVMName == vm.name,
                  !model.isProfileIdentityImpersonating else {
                selectedManagement = nil
                publicServiceStatus = "Account, organization, or selected VM changed. Refresh before trying again."
                return
            }
            guard fresh.canManage else { throw NativeVMWorkspaceClientError.permissionDenied }
            let result = try await operation(client, fresh)
            guard capturedScope == inventoryScope, selectedVMName == vm.name else {
                selectedManagement = nil
                publicServiceStatus = "The service change may have been accepted. Refresh the current VM before continuing."
                return
            }
            selectedManagement = try await client.loadManagement(for: vm.name)
            publicServiceStatus = result
        } catch {
            publicServiceStatus = error.localizedDescription
            if error as? NativeVMWorkspaceClientError == .uncertainOutcome { detailReloadToken += 1 }
        }
    }

    private func makeWorkspaceClient() throws -> NativeVMWorkspaceClient {
        try NativeVMWorkspaceClient(
            apiBaseURL: model.settings.apiBaseURL,
            userID: model.userIDForRequests,
            token: model.authTokenForRequests,
            organizationID: model.selectedOrganizationID.isEmpty || model.selectedOrganizationID == "personal" ? nil : model.selectedOrganizationID
        )
    }

    private func detailRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(LocalizedStringKey(title))
                .foregroundStyle(theme.textTertiary)
                .frame(width: 150, alignment: .leading)
            Text(value)
                .foregroundStyle(theme.textSecondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 12, weight: .medium))
    }

    @MainActor
    private func loadWorkspaceInventory() async {
        if model.isVisualFixture {
            let items = (model.infrastructureVMInventory ?? []).map { vm in
                NativeVMInventoryItem(
                    name: vm.name,
                    owner: vm.owner ?? "visual-review",
                    createdBy: vm.createdBy,
                    organizationID: nil,
                    organizationName: "Hanasand",
                    accessUsers: vm.accessUsers ?? [],
                    managed: true,
                    canAssignOrganization: false,
                    status: vm.status,
                    statusReason: nil,
                    statusCheckedAt: vm.lastChecked,
                    deletedAt: nil,
                    deleteAfter: nil,
                    deletionError: nil,
                    restoredInstanceMissing: nil,
                    primaryHost: "Inspur",
                    failoverHost: nil,
                    failoverPremium: false,
                    failoverEnabled: false,
                    alwaysRunningPremium: false,
                    alwaysRunningEnabled: false,
                    type: vm.type,
                    architecture: vm.architecture,
                    created: vm.created,
                    lastUsed: vm.lastUsed,
                    cpuLimit: vm.cpuLimit,
                    memoryLimit: vm.memoryLimit,
                    imageDescription: vm.description,
                    imageOS: vm.imageOS,
                    imageVersion: vm.imageVersion,
                    ipv4: vm.ipv4,
                    lastChecked: vm.lastChecked
                )
            }
            inventorySnapshot = NativeVMInventorySnapshot(items: items, isComplete: true, warnings: [])
            inventoryError = ""
            isRefreshingInventory = false
            return
        }
        guard model.hasHanasandAuth else {
            inventorySnapshot = nil
            inventoryError = ""
            return
        }
        let currentScope = inventoryScope
        isRefreshingInventory = true
        inventoryError = ""
        defer { if !Task.isCancelled && inventoryScope == currentScope { isRefreshingInventory = false } }
        do {
            let client = try NativeVMWorkspaceClient(
                apiBaseURL: model.settings.apiBaseURL,
                userID: model.userIDForRequests,
                token: model.authTokenForRequests,
                organizationID: model.selectedOrganizationID.isEmpty || model.selectedOrganizationID == "personal" ? nil : model.selectedOrganizationID
            )
            let result = try await client.loadInventory()
            guard !Task.isCancelled, inventoryScope == currentScope else { return }
            selection.formIntersection(result.items.filter { !$0.isScheduledForDeletion }.map(\.name))
            inventorySnapshot = result
            if result.isComplete { inventoryError = "" }
            if result.isComplete, let selectedVMName, !result.items.contains(where: { $0.name == selectedVMName }) {
                self.selectedVMName = nil
            }
        } catch {
            guard !Task.isCancelled, inventoryScope == currentScope else { return }
            if let failure = error as? NativeVMWorkspaceClientError,
               [.permissionDenied, .httpStatus(401), .httpStatus(403)].contains(failure) {
                inventorySnapshot = nil
            }
            inventoryError = "VM inventory could not be loaded: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func loadSelectedVMDetails() async {
        selectedDetails = nil
        selectedMetrics = []
        selectedManagement = nil
        guard let name = selectedVMName else { return }
        guard model.hasHanasandAuth else {
            detailStatus = "Sign in to load VM details."
            return
        }
        let currentScope = inventoryScope
        detailStatus = "Loading VM details, metric history, and public services…"
        do {
            let client = try NativeVMWorkspaceClient(
                apiBaseURL: model.settings.apiBaseURL,
                userID: model.userIDForRequests,
                token: model.authTokenForRequests,
                organizationID: model.selectedOrganizationID.isEmpty || model.selectedOrganizationID == "personal" ? nil : model.selectedOrganizationID
            )
            async let details = captureVMRead { try await client.loadDetails(for: name) }
            async let metrics = captureVMRead { try await client.loadMetrics(for: name) }
            async let management = captureVMRead { try await client.loadManagement(for: name) }
            let (detailsResult, metricsResult, managementResult) = await (details, metrics, management)
            guard !Task.isCancelled, selectedVMName == name, inventoryScope == currentScope else { return }
            selectedDetails = try? detailsResult.get()
            selectedMetrics = (try? metricsResult.get()) ?? []
            selectedManagement = try? managementResult.get()
            let failures = [
                vmReadFailure(detailsResult),
                vmReadFailure(metricsResult),
                vmReadFailure(managementResult),
            ].compactMap { $0 }
            if let failure = failures.first {
                detailStatus = selectedDetails == nil
                    ? "Some VM data could not be loaded: \(failure)"
                    : "Some VM data is unavailable: \(failure)"
            } else {
                detailStatus = selectedDetails == nil ? "No stored host details were returned." : "VM details refreshed."
            }
        } catch {
            guard !Task.isCancelled, selectedVMName == name, inventoryScope == currentScope else { return }
            detailStatus = "VM details could not be loaded: \(error.localizedDescription)"
        }
    }

    private func captureVMRead<Value>(_ operation: () async throws -> Value) async -> Result<Value, Error> {
        do { return .success(try await operation()) }
        catch { return .failure(error) }
    }

    private func vmReadFailure<Value>(_ result: Result<Value, Error>) -> String? {
        guard case let .failure(error) = result else { return nil }
        return error.localizedDescription
    }
}
