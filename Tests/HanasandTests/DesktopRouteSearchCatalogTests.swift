import XCTest
@testable import Hanasand

final class DesktopRouteSearchCatalogTests: XCTestCase {
    private struct MatchItem {
        let id: String
        let title: String
        let path: String?
        let aliases: [String]
        let isPage: Bool
    }

    func testEveryNativeDashboardRouteResolvesToANativeDestination() {
        let paths = NativeDashboardDetail.routeRegistry
        XCTAssertGreaterThan(paths.count, 100)
        XCTAssertEqual(Set(paths).count, paths.count, "The native route catalog should not contain duplicate paths")

        for path in paths {
            XCTAssertTrue(NativeDashboardDetail.hasNativePanel(for: path), "Missing native panel for \(path)")
            guard let url = URL(string: "https://hanasand.com\(path)"),
                  let route = BrowserWorkspaceModel.nativeRoute(for: url.absoluteString) else {
                XCTFail("Could not resolve registered route \(path)")
                continue
            }
            XCTAssertTrue(
                BrowserWorkspaceModel.hasNativeDestination(for: route.path),
                "Resolved path \(path) to \(route.path), which has no native destination"
            )
        }
    }

    func testCmdKCatalogIncludesTheExactVMShortcutAndLocalizedRouteNames() {
        let vmPath = "/vms"
        XCTAssertTrue(NativeDashboardDetail.routeRegistry.contains(vmPath))
        XCTAssertEqual(BrowserWorkspaceModel.nativeRoute(for: "https://hanasand.com\(vmPath)")?.path, vmPath)
        let vmItem = MatchItem(
            id: "route:/vms",
            title: "VMs",
            path: vmPath,
            aliases: DesktopRouteSearchMatcher.aliases(title: "VMs", path: vmPath),
            isPage: true
        )
        for query in ["vms", "virtual machines", "virtuelle maskiner", "máquinas virtuales"] {
            XCTAssertEqual(orderedResults(query, [vmItem]).first?.path, vmPath, "Cmd+K should put the exact match first for \(query)")
        }

        let mailSection = MatchItem(
            id: "section:mail", title: "Mail", path: "/mail",
            aliases: DesktopRouteSearchMatcher.aliases(title: "Mail", path: "mail"), isPage: false
        )
        let mailPage = MatchItem(
            id: "route:/mail", title: "Mail", path: "/mail",
            aliases: DesktopRouteSearchMatcher.aliases(title: "Mail", path: "/mail"), isPage: true
        )
        let mailMatches = orderedResults("Mail", [mailSection, mailPage])
        XCTAssertEqual(mailMatches.count, 1)
        XCTAssertEqual(mailMatches.first?.id, "route:/mail", "Duplicate section/page names should prefer the route")

        let hostPage = MatchItem(id: "route:/system/hosts", title: "Hosts", path: "/system/hosts", aliases: ["infrastructure"], isPage: true)
        let aliasCollision = MatchItem(id: "route:/fake", title: "Another page", path: "/fake", aliases: ["/system/hosts"], isPage: true)
        XCTAssertEqual(orderedResults("/system/hosts", [aliasCollision, hostPage]).first?.path, "/system/hosts",
                       "Exact canonical paths should take priority over aliases")

        let mailRoute = BrowserWorkspaceModel.nativeRoute(for: "https://hanasand.com/mail")
        XCTAssertEqual(mailRoute?.path, "/mail", "Exact canonical route should beat the duplicated section alias")
    }

    private func exactMatch(_ query: String, _ items: [MatchItem]) -> [MatchItem] {
        DesktopRouteSearchMatcher.exactMatches(
            query: query,
            items: items,
            title: \.title,
            path: \.path,
            aliases: \.aliases,
            identifier: \.id,
            prefer: { lhs, rhs in
                if lhs.isPage != rhs.isPage { return lhs.isPage }
                return lhs.id < rhs.id
            }
        )
    }

    private func orderedResults(_ query: String, _ items: [MatchItem]) -> [MatchItem] {
        DesktopRouteSearchMatcher.orderedResults(
            query: query,
            items: items,
            title: \.title,
            path: \.path,
            aliases: \.aliases,
            searchableText: { "\($0.title) \($0.path ?? "")" },
            identifier: \.id,
            prefer: { lhs, rhs in
                if lhs.isPage != rhs.isPage { return lhs.isPage }
                return lhs.id < rhs.id
            },
            score: { item in
                DesktopRouteSearchMatcher.normalized(item.title) == DesktopRouteSearchMatcher.normalized(query) ? 4 : 1
            }
        )
    }
}
