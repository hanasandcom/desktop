import XCTest
@testable import Hanasand

final class SidebarCatalogTests: XCTestCase {
    private let english = Locale(identifier: "en")

    @MainActor func testAllDashboardDestinationsAreAvailableOnce() {
        let model = DesktopAgentModel(visualFixture: ())
        let groups = SidebarCatalog.groups(model, query: "", locale: english)
        let entries = groups.flatMap(\.entries)
        let ids = entries.map(\.id)
        let expected = (model.dashboardActions + model.adminActions + model.quickAppActions)
            .map(\.sidebarID).filter { SidebarCatalog.dedicatedRoutes[$0] == nil }
        XCTAssertEqual(ids.sorted(), (expected + (SidebarCatalog.primary + SidebarCatalog.secondary).map(\.rawValue)).sorted())
        XCTAssertEqual(ids.count, Set(ids).count)
        XCTAssertEqual(groups.first?.entries.map(\.title), ["Chat", "Mail", "Images", "Infrastructure", "Workspace", "Updates"])
        XCTAssertEqual(groups.last?.title, "Shortcuts")
        XCTAssertEqual(groups.dropLast().last?.title, "Administration")
        XCTAssertEqual(groups.last?.entries.filter { $0.path?.hasPrefix("mailto:") == true }.first?.title, "Contact")
        XCTAssertEqual(groups.first { $0.title == "Traffic" }?.entries.map(\.id),
                       ["/traffic", "/traffic/recent", "/traffic/map", "/traffic/blocklist", "/system/rates"])
        for path in ["/mail", "/images/library", "/system/hosts"] {
            XCTAssertEqual(entries.filter { $0.isSelected(section: .dashboard, path: path) }.count, 1)
            XCTAssertTrue(groups.first?.entries.contains { $0.path == path } == true)
        }
        for entry in entries {
            let result = SidebarCatalog.groups(model, query: entry.path ?? entry.title, locale: english)
            XCTAssertEqual(result.first?.entries.first?.id, entry.id, entry.title)
        }
    }

    @MainActor func testSearchRanksExactDestinationsBeforeDescriptionsAndAliases() {
        let model = DesktopAgentModel(visualFixture: ())
        let examples = ["VMs": "/vms", "Hosts": "server", "Mail": "mail", "Actors": "/ti/profiles",
                        "Virtuelle maskiner": "/vms", "Máquinas virtuales": "/vms", "Updates": "updates",
                        "Host Updates": "/system/updates", "Documents": "documents", "Profile": "/profile"]
        for (query, id) in examples {
            let groups = SidebarCatalog.groups(model, query: query, locale: english)
            XCTAssertEqual(groups.first?.entries.first?.id, id, query)
        }
        XCTAssertTrue(SidebarCatalog.groups(model, query: "missing-tool-not-found", locale: english).isEmpty)
    }

    @MainActor func testShortcutPathsPreserveDistinctAppAndDashboardPages() {
        for section in [DesktopSection.updates, .settings, .documents] {
            XCTAssertNil(DesktopRouteSearchPalette.path(for: section))
        }
        for (path, section) in SidebarCatalog.dedicatedRoutes {
            XCTAssertEqual(DesktopRouteSearchPalette.path(for: section), path)
        }
    }

    @MainActor func testSearchAndBackToMainSection() {
        let model = DesktopAgentModel(visualFixture: ())
        let groups = SidebarCatalog.groups(model, query: "GitHub", locale: english)
        XCTAssertTrue(groups.flatMap(\.entries).contains { $0.title == "GitHub" })
        model.selectedSection = .images
        model.openNativeDashboard(path: "/vms", label: "VMs", loadData: false)
        model.openNativeDashboard(path: "/system/hosts", label: "Hosts", loadData: false)
        model.closeNativeDashboardPage()
        XCTAssertEqual(model.selectedSection, .images)
        XCTAssertNil(model.selectedDashboardPath)
    }
}
