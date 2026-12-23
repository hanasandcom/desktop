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
    static let secondary: [DesktopSection] = [.control, .ide, .documents]
    static let dedicatedRoutes: [String: DesktopSection] = ["/mail": .mail, "/images/library": .images]

    @MainActor static func groups(_ model: DesktopAgentModel, query: String, locale: Locale) -> [NativeToolsSection] {
        let pages = model.dashboardActions.filter { dedicatedRoutes[$0.sidebarID] == nil }
        let admin = model.adminActions
        let sections = NativeToolsCatalog.sections(dashboard: pages, administration: admin)
        let grouped = Set(sections.flatMap { $0.actions.map(\.sidebarID) })
        // Include Explore itself and any future destinations without a catalog category.
        let other = (pages + admin).filter { !grouped.contains($0.sidebarID) }
        func matches(_ action: DesktopAction) -> Bool {
            query.isEmpty || [action.title, action.subtitle, action.sidebarID].contains {
                $0.localizedStandardContains(query) || locale.desktopText($0).localizedStandardContains(query)
            }
        }
        var results = query.isEmpty ? sections :
            NativeToolsCatalog.sections(dashboard: pages, administration: admin, query: query, locale: locale)
        let extras = other.filter(matches)
        if !extras.isEmpty { results.insert(NativeToolsSection(title: "Tools", actions: extras), at: 0) }
        let shortcuts = model.quickAppActions.filter(matches)
        if !shortcuts.isEmpty { results.append(NativeToolsSection(title: "Shortcuts", actions: shortcuts)) }
        return results
    }
}
