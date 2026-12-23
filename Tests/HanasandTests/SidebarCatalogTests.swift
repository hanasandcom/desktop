import XCTest
@testable import Hanasand

final class SidebarCatalogTests: XCTestCase {
    @MainActor func testAllDashboardDestinationsAreAvailableOnce() {
        let model = DesktopAgentModel(visualFixture: ())
        let groups = SidebarCatalog.groups(model, query: "", locale: .init(identifier: "en"))
        let ids = groups.flatMap { $0.actions.map(\.sidebarID) } + Array(SidebarCatalog.dedicatedRoutes.keys)
        let expected = (model.dashboardActions + model.adminActions + model.quickAppActions).map(\.sidebarID)
        XCTAssertEqual(ids.sorted(), expected.sorted())
        XCTAssertEqual(ids.count, Set(ids).count)
        XCTAssertEqual(SidebarCatalog.primary, [.command, .mail, .images, .server, .browser, .updates])
        XCTAssertFalse((SidebarCatalog.primary + SidebarCatalog.secondary).contains(.dashboard))
        XCTAssertEqual(SidebarCatalog.dedicatedRoutes, ["/mail": .mail, "/images/library": .images])
    }

    @MainActor func testSearchAndBackToMainSection() {
        let model = DesktopAgentModel(visualFixture: ())
        let groups = SidebarCatalog.groups(model, query: "GitHub", locale: .init(identifier: "en"))
        XCTAssertTrue(groups.flatMap(\.actions).contains { $0.title == "GitHub" })
        model.selectedSection = .images
        model.openNativeDashboard(path: "/vms", label: "VMs", loadData: false)
        model.openNativeDashboard(path: "/system/hosts", label: "Hosts", loadData: false)
        model.closeNativeDashboardPage()
        XCTAssertEqual(model.selectedSection, .images)
        XCTAssertNil(model.selectedDashboardPath)
    }
}
