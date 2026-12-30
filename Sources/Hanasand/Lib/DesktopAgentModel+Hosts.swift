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
    func prepareVisualHostOverviewFixture() {
        guard isVisualFixture else { return }
        let response = """
        {
          "hosts": [
            {"id":"inspur","name":"Inspur","address":"inspur.example.invalid","username":"visual-review","status":"online","hostname":"review-host-01","operatingSystem":"Ubuntu 24.04 LTS"},
            {"id":"ovh","name":"OVH","address":"ovh.example.invalid","username":"visual-review","status":"offline","hostname":"review-host-02","operatingSystem":"Ubuntu 24.04 LTS"}
          ],
          "users": [
            {"id":"visual-review-user","name":"Visual Review","username":"review","keyCount":2}
          ]
        }
        """
        guard let data = response.data(using: .utf8),
              let overview = try? JSONDecoder().decode(HostOverviewEnvelope.self, from: data) else {
            hostOverview = nil
            hostOverviewStatus = "Visual host fixture could not be loaded."
            return
        }
        hostOverview = overview
        hostOverviewIdentity = infrastructureIdentity
        hostOverviewStatus = "Loaded 2 hosts and 1 SSH access user."
    }

    func prepareVisualVMInventoryFixture() {
        guard isVisualFixture else { return }
        settings.authToken = "visual-review-only"
        settings.userID = "visual-review"
        let rows: [[String: Any]] = [
            ("aaSylh", "stopped", "1", "1GB"),
            ("BAKdod", "stopped", "1", "1GB"),
            ("BPSZMk", "stopped", "1", "1GB"),
            ("CKPGeC", "stopped", "1", "8GB"),
            ("codex-mouiw0", "stopped", "1", "1GB"),
            ("codex-mouiy4", "stopped", "1", "1GB"),
            ("czJEFu", "stopped", "1", "1GB"),
            ("original-cs2", "stopped", "1", "1GB"),
            ("pd-desktop-check-1227", "running", "2", "4GB"),
            ("QLmYWM", "stopped", "1", "1GB"),
            ("quickhello1219", "stopped", "1", "1GB"),
            ("QzeOSA", "stopped", "1", "1GB"),
            ("rKXcFL", "stopped", "1", "1GB"),
            ("rULrzt", "stopped", "1", "1GB"),
            ("Smnpva", "stopped", "1", "1GB"),
            ("testchillern", "stopped", "1", "1GB"),
            ("tuatara-one-kingston", "stopped", "1", "1GB"),
            ("turtle-one-duda", "stopped", "1", "1GB"),
        ].map { row in
            let (name, status, cpu, memory) = row
            return [
                "name": name,
                "owner": "eirikhanasand",
                "access_users": ["eirikhanasand"],
                "status": status,
                "type": "VM",
                "architecture": "x86_64",
                "created": "2026-01-15T10:00:00Z",
                "last_used": "2026-12-26T19:42:00Z",
                "config_image_os": "Ubuntu",
                "config_image_version": "24.04 LTS",
                "limits_cpu": cpu,
                "limits_memory": memory,
                "ipv4": "",
                "last_checked": "2026-12-27T10:00:00Z",
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rows),
              let snapshot = try? JSONDecoder().decode([DashboardVM].self, from: data) else {
            infrastructureVMInventory = []
            infrastructureVMInventoryStatus = "Visual VM fixture could not be loaded."
            return
        }
        infrastructureVMInventory = snapshot
        infrastructureVMInventoryIdentity = infrastructureIdentity
        infrastructureVMInventoryStatus = ""
    }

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

    var infrastructureIdentity: String {
        let scope = [settings.apiBaseURL.normalizedBaseURL.absoluteString, userIDForRequests,
                     authTokenForRequests, selectedOrganizationID, String(isProfileIdentityImpersonating)]
        return SHA256.hash(data: Data(scope.joined(separator: "|").utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func loadHostOverview() async {
        guard !isVisualFixture else { return }
        let cacheIdentity = infrastructureIdentity
        let cacheKey = "hostOverview.v1"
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

        // Store a single short-lived workspace snapshot, excluding SSH access lists and credentials.
        if hostOverview == nil, let data = UserDefaults.standard.data(forKey: cacheKey),
           let snapshot = try? JSONDecoder().decode(HostListCache.self, from: data),
           snapshot.identity == cacheIdentity, snapshot.expiresAt > Date(),
           Set(snapshot.hosts.map(\.id)).count == snapshot.hosts.count {
            hostOverview = HostOverviewEnvelope(cachedHosts: snapshot.hosts)
        }
        let hasCachedOverview = hostOverview != nil
        isLoadingHostOverview = !hasCachedOverview
        if !hasCachedOverview { hostOverviewStatus = "Loading hosts and SSH access" }
        defer { if hostOverviewLoadID == loadID { isLoadingHostOverview = false } }
        do {
            let envelope: HostOverviewEnvelope = try await requestJSON(
                settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("host-overview"), authenticated: true
            )
            guard !Task.isCancelled, hostOverviewLoadID == loadID, cacheIdentity == infrastructureIdentity else { return }
            hostOverview = envelope
            let snapshot = HostListCache(identity: cacheIdentity, hosts: envelope.hosts, expiresAt: Date().addingTimeInterval(3600))
            UserDefaults.standard.set(try? JSONEncoder().encode(snapshot), forKey: cacheKey)
            hostOverviewStatus = envelope.hosts.isEmpty ? "No hosts were reported." : "Loaded \(envelope.hosts.count) hosts and \(envelope.users.count) SSH access users."
        } catch {
            guard !Task.isCancelled, hostOverviewLoadID == loadID, cacheIdentity == infrastructureIdentity else { return }
            if case DashboardRequestError.httpStatus(let status) = error, [401, 403].contains(status) {
                hostOverview = nil
                UserDefaults.standard.removeObject(forKey: cacheKey)
            }
            hostOverviewStatus = "Could not load hosts: \(error.localizedDescription)"
        }
    }

    func loadInfrastructureVMInventory() async {
        guard !isVisualFixture else { return }
        if infrastructureVMInventoryIdentity != infrastructureIdentity {
            infrastructureVMInventory = nil
            infrastructureOtherWorkspaceVMCounts = []
        }
        await loadOrganizationDirectory()
        guard !Task.isCancelled else { return }
        let identity = infrastructureIdentity
        if infrastructureVMInventoryIdentity != identity {
            infrastructureVMInventory = nil
            infrastructureOtherWorkspaceVMCounts = []
            infrastructureVMInventoryIdentity = identity
        }
        let loadID = UUID()
        infrastructureVMInventoryLoadID = loadID
        guard hasHanasandAuth,
              settings.impersonationToken.isEmpty,
              settings.impersonatingUserID.isEmpty else {
            infrastructureVMInventory = nil
            isLoadingInfrastructureVMInventory = false
            infrastructureVMInventoryStatus = hasHanasandAuth ? "Return to your own account to view VM access." : "Sign in to view accessible VMs."
            return
        }
        let hadCachedInventory = infrastructureVMInventory != nil
        isLoadingInfrastructureVMInventory = !hadCachedInventory
        defer { if infrastructureVMInventoryLoadID == loadID { isLoadingInfrastructureVMInventory = false } }
        do {
            let account = userIDForRequests.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")) ?? ""
            guard !account.isEmpty, let endpoint = nativeEndpoint(for: "/vms"), endpoint.authenticated else {
                throw NativeVMWorkspaceClientError.invalidEndpoint
            }
            let url = endpoint.baseURL.appendingAPIPath(endpoint.path)
            let snapshot: DashboardVMEnvelope = try await requestJSON(url, authenticated: true)
            guard !Task.isCancelled, infrastructureVMInventoryLoadID == loadID, identity == infrastructureIdentity else { return }
            infrastructureVMInventory = snapshot.resolvedVMs
            infrastructureVMInventoryStatus = snapshot.resolvedVMs.isEmpty ? "No accessible VMs were found." : ""
            await loadOtherWorkspaceVMCounts(account: account, selectedOrganizationID: selectedOrganizationID)
        } catch {
            guard !Task.isCancelled, infrastructureVMInventoryLoadID == loadID, identity == infrastructureIdentity else { return }
            if case DashboardRequestError.httpStatus(let status) = error, [401, 403].contains(status) {
                infrastructureVMInventory = nil
            }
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
        let scope = infrastructureIdentity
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
            guard !Task.isCancelled, hostUpdatesLoadID == loadID, scope == infrastructureIdentity,
                  selectedDashboardPath == "/system/updates" || isHostsPageActive,
                  selectedHostUpdatesHost == host, envelope.host == host else { return }
            hostUpdates = envelope
            hostUpdatesStatus = envelope.status.status == "unknown" ? "Waiting for \(host.title) to report." : "Loaded \(host.title) update status and \(envelope.history.count) history entries."
        } catch {
            guard !Task.isCancelled, hostUpdatesLoadID == loadID else { return }
            hostUpdates = nil
            hostUpdatesStatus = "Could not load \(host.title) updates: \(error.localizedDescription)"
        }
    }
}

private struct HostListCache: Codable {
    let identity: String
    let hosts: [HostOverviewEnvelope.Host]
    let expiresAt: Date
}
