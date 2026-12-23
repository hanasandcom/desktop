import XCTest
@testable import Hanasand

final class VMUsageTests: XCTestCase {
    func testBulkSamplesAcceptNumericStringsAndPreserveZero() throws {
        let data = Data("""
        [{"name":"small","cpu_usage_percent":"0.00","ram_used_mb":256},
         {"name":"large","cpu_usage_percent":12.5,"ram_used_mb":"2048"},
         {"name":"unknown","cpu_usage_percent":null,"ram_used_mb":"NaN","limits_cpu":"4"}]
        """.utf8)
        let samples = try JSONDecoder().decode([VMUsage].self, from: data)
        XCTAssertEqual(samples.map(\.name), ["small", "large", "unknown"])
        XCTAssertEqual(samples.map(\.cpuLabel), ["0.0%", "12.5%", nil])
        XCTAssertEqual(samples.map(\.memoryLabel), ["256 MiB", "2.0 GiB", nil])
    }

    @MainActor func testInventoryDecodesAddressAndOSForAccessibleVM() throws {
        let model = DesktopAgentModel(visualFixture: ())
        model.settings.userID = "member"
        model.settings.authToken = "fixture"
        let endpoint = try XCTUnwrap(model.nativeEndpoint(for: "/vms"))
        XCTAssertTrue(endpoint.authenticated)
        XCTAssertEqual(endpoint.path, "vms/member")
        let data = Data("""
        [{"name":"vm-1","device_eth0_ipv4_address":"192.0.2.19","config_image_os":"ubuntu",
          "config_image_version":"24.04","status":"Running","access_users":["member"]}]
        """.utf8)
        let inventory = try JSONDecoder().decode(DashboardVMEnvelope.self, from: data)
        let machine = try XCTUnwrap(inventory.resolvedVMs.first)
        XCTAssertEqual(machine.ipv4, "192.0.2.19")
        XCTAssertEqual(machine.imageOS, "ubuntu")
        XCTAssertEqual(machine.imageVersion, "24.04")
        XCTAssertEqual(machine.accessUsers, ["member"])
    }
}
