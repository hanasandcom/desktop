import Foundation

extension DesktopAction {
    var sidebarID: String {
        switch kind {
        case .route(let path): path
        case .url(let url): url
        case .task: title
        }
    }
}

enum SidebarCatalog {
    static let primary: [DesktopSection] = [.command, .mail, .images, .server, .browser, .updates]
    static let secondary: [DesktopSection] = [.documents, .ide, .control]
    static let dedicatedRoutes: [String: DesktopSection] = [
        "/mail": .mail, "/images/library": .images, "/system/hosts": .server
    ]

    enum Entry: Identifiable {
        case section(DesktopSection)
        case action(DesktopAction)

        var id: String {
            switch self {
            case .section(let section): section.rawValue
            case .action(let action): action.sidebarID
            }
        }

        var title: String {
            switch self {
            case .section(let section): section.title
            case .action(let action): action.sidebarID.hasPrefix("mailto:") ? "Contact" : action.title
            }
        }

        var icon: String {
            switch self {
            case .section(let section): section.icon
            case .action(let action): action.icon
            }
        }

        var path: String? {
            switch self {
            case .section(let section): dedicatedRoutes.first { $0.value == section }?.key
            case .action(let action): action.sidebarID
            }
        }

        func isSelected(section: DesktopSection, path: String?) -> Bool {
            if section == .dashboard { return path != nil && self.path == path }
            return id == section.rawValue
        }

        func rank(_ query: String, group: String, locale: Locale) -> Int? {
            let matcher = DesktopRouteSearchMatcher.self
            let names = [title, locale.desktopText(title), path ?? ""]
            if names.contains(where: { matcher.normalized($0) == query }) { return 0 }
            var aliases = matcher.aliases(title: title, path: path ?? id)
            if case .action(let action) = self { aliases += NativeToolsCatalog.searchAliases(for: action) }
            if aliases.contains(where: { matcher.normalized($0) == query }) { return 1 }
            if names.contains(where: { matcher.normalized($0).contains(query) }) { return 2 }
            var terms = aliases + [group]
            if case .action(let action) = self { terms.append(action.subtitle) }
            return terms.contains { $0.localizedStandardContains(query) || locale.desktopText($0).localizedStandardContains(query) } ? 3 : nil
        }
    }

    struct Group: Identifiable {
        let title: String
        let entries: [Entry]

        var id: String { title }
    }

    // These keys order the model's available destinations. A missing action never creates a link.
    private static let layout: [(String, [String])] = [
        ("", primary.map(\.rawValue)),
        ("Tools", ["/dashboard", "/tools", "control", "ide", "/repositories", "/support"]),
        ("Files", ["documents", "/scan", "/upload", "/s", "/g", "/notes", "/thesis", "/content/articles", "/content/thoughts"]),
        ("Servers", ["/vms", "/system", "/system/containers", "/system/updates", "/status", "/system/ai", "/dashboard/tests"]),
        ("Automation", ["/dashboard/automations", "/automation/health", "/automation/cron", "/system/cron"]),
        ("Traffic", ["/traffic", "/traffic/recent", "/traffic/map", "/traffic/blocklist", "/system/rates"]),
        ("Monitoring", ["/cases", "/findings", "/findings/actions", "/watchlists", "/dashboard/delivery-history",
                        "/rules/match", "/rules/analysis", "/rules/detection", "/rules/tuning"]),
        ("Logs", ["/logs", "/logs/realtime", "/logs/search", "/logs/errors"]),
        ("Intelligence", ["/ti", "/ti/activity", "/ti/profiles", "/ti/sources", "/ti/runs", "/ti/captures", "/ti/timeliness"]),
        ("Security", ["/authenticator", "/pwned", "/scanner", "/sandbox", "/vulnerability-findings"]),
        ("Organization", ["/organization-workspace", "/organizations/team", "/organizations/settings", "/organizations/events",
                          "/organizations/activity", "/organization-privacy", "/subscription", "/organization-api-keys",
                          "/dashboard/management/service-accounts", "/integrations"]),
        ("Account & API", ["/profile", "/api", "/api/openapi"]),
        ("Administration", ["/management", "/users", "/role", "/organizations", "/db", "/db/backups", "/db/restore"])
    ]

    @MainActor static func makeGroups(_ model: DesktopAgentModel) -> [Group] {
        let actions = model.dashboardActions + model.adminActions + model.quickAppActions
        let entries = (primary + secondary).map(Entry.section) + actions.filter { dedicatedRoutes[$0.sidebarID] == nil }.map(Entry.action)
        var remaining = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var groups = layout.compactMap { title, keys -> Group? in
            let items = keys.compactMap { remaining.removeValue(forKey: $0) }
            return items.isEmpty ? nil : Group(title: title, entries: items)
        }
        let extras = entries.filter { remaining.removeValue(forKey: $0.id) != nil }
        if !extras.isEmpty { groups.append(Group(title: "Shortcuts", entries: extras)) }

        return groups
    }

    @MainActor static func groups(_ model: DesktopAgentModel, query: String, locale: Locale) -> [Group] {
        let groups = model.sidebarGroups
        if query.isEmpty { return groups }
        let needle = DesktopRouteSearchMatcher.normalized(query)
        guard !needle.isEmpty else { return groups }
        let matches = groups.flatMap { group in
            group.entries.compactMap { entry in
                entry.rank(needle, group: group.title, locale: locale).map { ($0, entry) }
            }
        }.sorted { $0.0 < $1.0 }
        return matches.isEmpty ? [] : [Group(title: "", entries: matches.map { $0.1 })]
    }
}
