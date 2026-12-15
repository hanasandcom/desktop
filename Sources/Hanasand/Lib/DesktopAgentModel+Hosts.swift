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

extension DesktopAgentModel {
    private var isHostsPageActive: Bool {
        selectedDashboardPath == "/system/hosts" || selectedSection == .server
    }

    var filteredHosts: [HostOverviewEnvelope.Host] {
        guard let hosts = hostOverview?.hosts else { return [] }
        let query = hostAccessSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return hosts }
        return hosts.filter { "\($0.name) \($0.id.rawValue) \($0.address) \($0.username) \($0.hostname ?? "") \($0.operatingSystem ?? "")".lowercased().contains(query) }
    }

    var filteredHostUsers: [HostOverviewEnvelope.AccessUser] {
        guard let users = hostOverview?.users else { return [] }
        let terms = hostUserSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().split(whereSeparator: \.isWhitespace)
        return users.filter { user in
            terms.allSatisfy { "\(user.name) \(user.username)".lowercased().contains($0) }
        }
    }

    var filteredHostUpdatePackages: [HostUpdateEnvelope.Status.Package] {
        guard let packages = hostUpdates?.status.pending else { return [] }
        let query = hostUpdatesSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return packages }
        return packages.filter { "\($0.name) \($0.version) \($0.repository) \($0.origin) \($0.security ? "security" : "regular")".lowercased().contains(query) }
    }

    var filteredHostUpdateHistory: [HostUpdateEnvelope.HistoryEntry] {
        guard let history = hostUpdates?.history else { return [] }
        let query = hostUpdatesSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return history }
        return history.filter { "\($0.status) \($0.packages.joined(separator: " ")) \($0.error ?? "")".lowercased().contains(query) }
    }

    var filteredHostInstalledPackages: [HostUpdateEnvelope.Status.InstalledPackage] {
        guard let installed = hostUpdates?.status.installed else { return [] }
        let query = hostUpdatesSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return installed }
        return installed.filter { "\($0.name) \($0.version)".lowercased().contains(query) }
    }

    func loadHostOverview() async {
        guard !isLoadingHostOverview else { return }
        let rawIdentity = "\(settings.apiBaseURL.normalizedBaseURL.absoluteString)|\(settings.userID)|\(settings.authToken)"
        let cacheIdentity = SHA256.hash(data: Data(rawIdentity.utf8)).map { String(format: "%02x", $0) }.joined()
        if hostOverviewIdentity != cacheIdentity {
            hostOverview = nil
            hostOverviewIdentity = cacheIdentity
            hostAccessSearch = ""
            hostUserSearch = ""
            expandedHostID = ""
        }
        let loadID = UUID()
        hostOverviewLoadID = loadID
        guard hostOverviewMayLoad(hasAuth: hasHanasandAuth,
                                  isImpersonating: !settings.impersonationToken.isEmpty || !settings.impersonatingUserID.isEmpty) else {
            hostOverview = nil
            isLoadingHostOverview = false
            hostOverviewStatus = hasHanasandAuth ? "Return to your own account to review host access." : "Sign in to review host access."
            return
        }

        let hasCachedOverview = hostOverview != nil
        isLoadingHostOverview = !hasCachedOverview
        if !hasCachedOverview { hostOverviewStatus = "Loading hosts and SSH access" }
        defer { if hostOverviewLoadID == loadID { isLoadingHostOverview = false } }
        do {
            let envelope: HostOverviewEnvelope = try await requestJSON(
                settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("host-overview"), authenticated: true
            )
            guard !Task.isCancelled, hostOverviewLoadID == loadID else { return }
            hostOverview = envelope
            hostOverviewStatus = envelope.hosts.isEmpty ? "No hosts were reported." : "Loaded \(envelope.hosts.count) hosts and \(envelope.users.count) SSH access users."
        } catch {
            guard !Task.isCancelled, hostOverviewLoadID == loadID else { return }
            hostOverviewStatus = "Could not load hosts: \(error.localizedDescription)"
        }
    }

    func loadInfrastructureVMInventory() async {
        await loadOrganizationDirectory()
        let rawIdentity = "\(settings.apiBaseURL.normalizedBaseURL.absoluteString)|\(settings.userID)|\(settings.authToken)|\(selectedOrganizationID)"
        let identity = SHA256.hash(data: Data(rawIdentity.utf8)).map { String(format: "%02x", $0) }.joined()
        if infrastructureVMInventoryIdentity != identity {
            infrastructureVMInventory = nil
            infrastructureVMInventoryIdentity = identity
        }
        let loadID = UUID()
        infrastructureVMInventoryLoadID = loadID
        guard hasHanasandAuth,
              settings.impersonationToken.isEmpty,
              settings.impersonatingUserID.isEmpty else {
            isLoadingInfrastructureVMInventory = false
            infrastructureVMInventoryStatus = hasHanasandAuth ? "Return to your own account to view VM access." : "Sign in to view accessible VMs."
            return
        }
        let hadCachedInventory = infrastructureVMInventory != nil
        isLoadingInfrastructureVMInventory = !hadCachedInventory
        defer { if infrastructureVMInventoryLoadID == loadID { isLoadingInfrastructureVMInventory = false } }
        do {
            let account = userIDForRequests.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")) ?? ""
            guard !account.isEmpty else { throw NativeVMWorkspaceClientError.invalidEndpoint }
            let url = settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("vms/access/\(account)")
            let snapshot: DashboardVMEnvelope = try await requestJSON(url, authenticated: true)
            guard !Task.isCancelled, infrastructureVMInventoryLoadID == loadID else { return }
            infrastructureVMInventory = snapshot.resolvedVMs
            infrastructureVMInventoryStatus = snapshot.resolvedVMs.isEmpty ? "No accessible VMs were found." : ""
            await loadOtherWorkspaceVMCounts(account: account, selectedOrganizationID: selectedOrganizationID)
        } catch {
            guard !Task.isCancelled, infrastructureVMInventoryLoadID == loadID else { return }
            infrastructureVMInventoryStatus = "Could not load VMs: \(error.localizedDescription)"
        }
    }

    private func loadOtherWorkspaceVMCounts(account: String, selectedOrganizationID: String) async {
        let accountID = userIDForRequests
        let token = authTokenForRequests
        let selectedOrganization = selectedOrganizationID
        var workspaces: [(id: String, name: String)] = []
        if !selectedOrganization.isEmpty { workspaces.append(("personal", "Personal")) }
        let activeMemberships = organizationDirectorySnapshotUserID == accountID ? organizationMemberships : []
        workspaces += activeMemberships
            .filter { $0.status == "active" && $0.id != selectedOrganization }
            .compactMap { membership in
                guard let organization = organizationDirectory.first(where: { $0.id == membership.id && $0.status == "active" }) else { return nil }
                return (organization.id, organization.name)
            }
        isLoadingOtherWorkspaceVMCounts = true
        defer { isLoadingOtherWorkspaceVMCounts = false }
        var counts: [InfrastructureWorkspaceVMCount] = []
        let url = settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("vms/access/\(account)")
        for workspace in workspaces {
            guard accountID == userIDForRequests, token == authTokenForRequests,
                  selectedOrganization == self.selectedOrganizationID else { return }
            do {
                var outgoing = request(url, authenticated: true)
                outgoing.setValue(workspace.id == "personal" ? nil : workspace.id, forHTTPHeaderField: "x-organization-id")
                let (data, response) = try await URLSession.shared.data(for: outgoing)
                try validateHTTP(response)
                let inventory = try JSONDecoder().decode(DashboardVMEnvelope.self, from: data)
                counts.append(InfrastructureWorkspaceVMCount(workspaceID: workspace.id, workspaceName: workspace.name, count: inventory.resolvedVMs.count))
            } catch {
                counts.append(InfrastructureWorkspaceVMCount(workspaceID: workspace.id, workspaceName: workspace.name, count: nil))
            }
        }
        guard accountID == userIDForRequests, token == authTokenForRequests,
              selectedOrganization == self.selectedOrganizationID else { return }
        infrastructureOtherWorkspaceVMCounts = counts
    }

    func loadHostUpdateStatus(for host: HostUpdateTarget) async {
        let loadID = UUID()
        hostUpdatesLoadID = loadID
        selectedHostUpdatesHost = host
        hostUpdates = nil
        hostUpdatesSearch = ""
        visibleHostUpdateLimit = 30
        guard hasHanasandAuth else {
            isLoadingHostUpdates = false
            hostUpdatesStatus = "Sign in to review automatic host updates."
            return
        }

        isLoadingHostUpdates = true
        hostUpdatesStatus = "Loading \(host.title) update status"
        defer { if hostUpdatesLoadID == loadID { isLoadingHostUpdates = false } }
        do {
            let url = URLComponents(url: settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("system/updates"), resolvingAgainstBaseURL: false)
                .map { components -> URL in
                    var value = components
                    value.queryItems = [URLQueryItem(name: "host", value: host.rawValue)]
                    return value.url ?? settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("system/updates")
                } ?? settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("system/updates")
            let envelope: HostUpdateEnvelope = try await requestJSON(url, authenticated: true)
            guard !Task.isCancelled, hostUpdatesLoadID == loadID, selectedDashboardPath == "/system/updates", selectedHostUpdatesHost == host, envelope.host == host else { return }
            hostUpdates = envelope
            hostUpdatesStatus = envelope.status.status == "unknown" ? "Waiting for \(host.title) to report." : "Loaded \(host.title) update status and \(envelope.history.count) history entries."
        } catch {
            guard !Task.isCancelled, hostUpdatesLoadID == loadID else { return }
            hostUpdates = nil
            hostUpdatesStatus = "Could not load \(host.title) updates: \(error.localizedDescription)"
        }
    }
}
