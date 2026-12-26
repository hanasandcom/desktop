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

    func openNativeDashboard(path: String, label: String, detailID: String? = nil, query: [String: String] = [:], loadData: Bool = true) {
        // New routes load once in NativeDashboardDetail. Reopening a mounted
        // path can still change its query or detail without a SwiftUI task restart.
        let samePage = selectedSection == .dashboard && selectedDashboardPath == path
        selectedDashboardPath = path
        selectedDashboardTitle = label
        selectedNativeDashboardDetailID = detailID ?? ""
        selectedNativeDashboardQuery = query
        if path != "/cases" && path != "/cases/intelligence" { nativeCaseHandoffContext = nil }
        selectedSection = .dashboard
        append(meta: "Dashboard", body: "Opened native \(label)", kind: .command)
        recordRun(title: label, detail: path, kind: .command)
        if samePage && loadData && !isVisualFixture {
            Task {
                guard selectedSection == .dashboard, selectedDashboardPath == path,
                      selectedNativeDashboardDetailID == (detailID ?? ""), selectedNativeDashboardQuery == query else { return }
                await loadNativeDashboardData()
            }
        }
    }

    func closeNativeDashboardPage() {
        if selectedSection == .dashboard { selectedSection = previousMainSection }
        selectedDashboardPath = nil
        selectedDashboardTitle = "Dashboard"
        nativeDashboardPayload = "Select a page in the sidebar."
        nativeDashboardStatus = "Ready"
        backupServices = []
        backupFiles = []
        notes = []
        selectedNoteID = ""
        noteDraftTitle = ""
        noteDraftContent = ""
        vulnerabilityReport = nil
        databaseOverview = nil
        trafficMetrics = nil
    }

    @discardableResult
    func openNativeHanasandRoute(_ route: BrowserNativeRoute, loadData: Bool = true) -> Bool {
        let hasNativeDestination = BrowserWorkspaceModel.hasNativeDestination(for: route.path)
        var query = route.query
        if let section = route.section { query["section"] = section }
        nativeCaseHandoffContext = route.path == "/cases" || route.path == "/cases/intelligence" ? route.caseContext : nil
        if route.path == "/cases" || route.path == "/cases/intelligence" {
            let requestedOrganizationID = route.caseContext?.organizationID
                ?? query["org"] ?? query["organizationId"] ?? query["orgId"]
            if let requestedOrganizationID, !requestedOrganizationID.isEmpty {
                nativeCaseHandoffContext = BrowserCaseHandoffContext(
                    organizationID: requestedOrganizationID,
                    alertID: route.caseContext?.alertID,
                    route: route.caseContext?.route
                )
            }
        }
        if let detailID = route.detailID {
            switch route.path {
            case "/s": selectedShareID = detailID
            case "/content/articles": selectedArticleID = detailID
            case "/content/thoughts": selectedThoughtID = detailID
            case "/users": selectedUserID = detailID; selectedUserProfileID = detailID; selectedUserProfile = nil
            case "/g":
                linkDraftID = detailID
                linkLookupID = detailID
            default: break
            }
        }
        if route.path == "/mail" {
            selectedSection = .mail
            if let mailboxUser = query["mailboxUser"], !mailboxUser.isEmpty {
                selectedMailAccountUser = mailboxUser
            }
            if let messageID = query["messageId"], !messageID.isEmpty {
                mailReaderVisible = false
                selectedMailboxID = query["mailboxId"] ?? ""
                selectedMailMessageID = messageID
                let requestedURL = mailOverviewURL()
                Task {
                    guard requestedURL == mailOverviewURL() else { return }
                    await loadMailOverview(openRequestedMessage: true)
                }
            }
        } else if route.path == "/browser" {
            selectedSection = .browser
        } else if route.path == "/ai" {
            openNativeDashboard(path: "/ai/workspace", label: route.label, detailID: route.detailID, query: query)
        } else if route.path == "/profile" {
            if let requestedUserID = route.detailID, requestedUserID != userIDForRequests {
                openNativeDashboard(path: "/public-profile", label: route.label, detailID: requestedUserID, query: query, loadData: loadData)
            } else {
                // Keep the signed-in account identity separate from the requested
                // subsection. ProfileNativePanel uses the detail ID to distinguish
                // the account from a public profile, while the query selects the
                // subsection and initial scroll target.
                let accountID = route.detailID ?? userIDForRequests
                openNativeDashboard(
                    path: "/profile",
                    label: route.label,
                    detailID: accountID.isEmpty ? nil : accountID,
                    query: query,
                    loadData: loadData
                )
            }
        } else {
            openNativeDashboard(path: route.path, label: route.label, detailID: route.detailID, query: query, loadData: loadData)
            if route.path == "/g", route.detailID != nil {
                Task {
                    guard let link = await lookupShortcutLink(),
                          let destination = shortcutDestinationURL(link.path) else { return }
                    if destination.host?.lowercased() == "hanasand.com",
                       destination.path == "/g" || destination.path.hasPrefix("/g/") {
                        nativeDashboardStatus = "This shortcut points to another shortcut. Open its destination from the Links panel."
                        return
                    }
                    openURL(destination.absoluteString, label: "Shortcut destination")
                }
            }
        }
        if !hasNativeDestination {
            nativeDashboardStatus = NativeRouteFallbackDetails.message(for: route.path)
        }
        return hasNativeDestination
    }

    private func shortcutDestinationURL(_ rawPath: String) -> URL? {
        let value = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let candidate: URL?
        if value.hasPrefix("/") {
            candidate = URL(string: value, relativeTo: settings.websiteBaseURL.normalizedBaseURL)?.absoluteURL
        } else if let parsed = URL(string: value), parsed.scheme != nil {
            candidate = parsed
        } else {
            candidate = URL(string: "https://\(value)")
        }
        guard let candidate,
              ["http", "https"].contains(candidate.scheme?.lowercased() ?? ""),
              candidate.host != nil, candidate.user == nil, candidate.password == nil else { return nil }
        return candidate
    }

    func openURL(_ rawValue: String, label: String) {
        guard let url = URL(string: rawValue) else {
            append(meta: label, body: "Invalid URL: \(rawValue)", kind: .error)
            return
        }
        if ["billing.stripe.com", "checkout.stripe.com"].contains(url.host?.lowercased() ?? "") {
            _ = openStripeInAppBrowser(url: rawValue, title: label, source: label)
            return
        }
        if BrowserWorkspaceModel.isHanasandOwnedURL(rawValue, configuredWebsiteBaseURL: settings.websiteBaseURL) {
            guard let route = BrowserWorkspaceModel.nativeRoute(for: rawValue, configuredWebsiteBaseURL: settings.websiteBaseURL) else {
                append(meta: label, body: "This Hanasand page does not have a native Desktop route yet.", kind: .note)
                return
            }
            _ = openNativeHanasandRoute(BrowserNativeRoute(
                path: route.path,
                label: route.label.isEmpty ? label : route.label,
                detailID: route.detailID,
                caseContext: route.caseContext,
                section: route.section,
                query: route.query
            ))
            return
        }
        NSWorkspace.shared.open(url)
        append(meta: "Opened \(label)", body: url.absoluteString, kind: .command)
    }

    @discardableResult
    func openStripeInAppBrowser(
        url rawValue: String,
        title: String,
        source: String
    ) -> Bool {
        guard let url = URL(string: rawValue),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              ["billing.stripe.com", "checkout.stripe.com"].contains(host),
              url.user == nil, url.password == nil,
              url.port == nil || url.port == 443 else {
            append(meta: "Stripe", body: "Could not open the secure Stripe page.", kind: .error)
            return false
        }
        openInlineBrowser(url: url.absoluteString, title: "Stripe \(title)", source: source, includeURLInActivityLog: false)
        return true
    }

    func importFileProviders(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        var urls: [URL] = []
        let group = DispatchGroup()

        for provider in providers {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                if let url = item as? URL {
                    urls.append(url)
                } else if let data = item as? Data,
                          let value = String(data: data, encoding: .utf8),
                          let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    urls.append(url)
                } else if let value = item as? String,
                          let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    urls.append(url)
                }
            }
        }

        group.notify(queue: .main) {
            Task { @MainActor in
                completion(urls)
            }
        }
    }

    func openServerLogsPage() {
        selectedSection = .server
        append(meta: "Server logs", body: "Loading logs in the native Server workspace.", kind: .command)
        Task { await checkServerLogs() }
    }


}
