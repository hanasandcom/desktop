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
}
