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

extension VMUsageTests {
    private func labels(_ machine: String, _ metrics: String) throws -> VMResourceLabels {
        let vm = try JSONDecoder().decode(DashboardVM.self, from: Data(machine.utf8))
        let sample = try JSONDecoder().decode(VMUsage?.self, from: Data(metrics.utf8))
        return VMResourceLabels(vm: vm, sample: sample)
    }

    func testRunningUsageWithAllocatedCapacity() throws {
        let vm = #"{"name":"a","status":"Running","limits_cpu":"4","limits_memory":"8GiB"}"#
        let result = try labels(vm, #"{"name":"a","cpu_usage_percent":"25","ram_used_mb":3482,"ram_total_mb":8000}"#)
        XCTAssertEqual(result.cpu, "25.0% · 4 vCPU")
        XCTAssertEqual(result.memory, "3.4/8 GB")
        XCTAssertEqual(try labels(vm, "null").memory, "8 GB")
        XCTAssertEqual(try labels(vm, #"{"name":"b","ram_used_mb":1024}"#).memory, "8 GB")
    }

    func testGuestCapacityAndStoppedVM() throws {
        let sample = #"{"name":"a","cpu_usage_percent":"0.23","cpu_cores":"1","ram_used_mb":710,"ram_total_mb":"2048"}"#
        let running = try labels(#"{"name":"a","status":"Running"}"#, sample)
        XCTAssertEqual(running.memory, "0.7/2 GB")
        XCTAssertEqual(running.cpu, "0.2% · 1 vCPU")
        let stopped = try labels(#"{"name":"a","status":"Stopped"}"#, sample)
        XCTAssertEqual(stopped.memory, "2 GB")
        XCTAssertEqual(stopped.cpu, "1 vCPU")
        let small = try labels(#"{"name":"a","status":"Online","limits_memory":"512MiB"}"#, #"{"name":"a","ram_used_mb":0}"#)
        XCTAssertEqual(small.memory, "0/512 MB")
    }
}
