import Foundation

/// The bulk metrics endpoint returns the last sample for each accessible machine.
struct VMUsage: Decodable {
    let name: String
    let cpu: Double?
    let memory: Double?
    let timestamp: String?

    enum CodingKeys: String, CodingKey {
        case name, cpu = "cpu_usage_percent", memory = "ram_used_mb", timestamp = "created_at"
    }

    init(from decoder: Decoder) throws {
        let row = try decoder.container(keyedBy: CodingKeys.self)
        name = try row.decode(String.self, forKey: .name)
        timestamp = try row.decodeIfPresent(String.self, forKey: .timestamp)
        func measurement(_ key: CodingKeys) -> Double? {
            let number = (try? row.decode(Double.self, forKey: key))
                ?? (try? row.decode(String.self, forKey: key)).flatMap(Double.init)
            guard let number, number.isFinite, number >= 0 else { return nil }
            return number
        }
        cpu = measurement(.cpu)
        memory = measurement(.memory)
    }

    var cpuLabel: String? { cpu.map { String(format: "%.1f%%", $0) } }
    var memoryLabel: String? {
        memory.map { $0 >= 1024 ? String(format: "%.1f GiB", $0 / 1024) : String(format: "%.0f MiB", $0) }
    }
}
