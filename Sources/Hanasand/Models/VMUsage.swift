import Foundation

/// The bulk metrics endpoint returns the last sample for each accessible machine.
struct VMUsage: Decodable {
    let name: String
    let cpu: Double?
    let memory: Double?
    let timestamp: String?
    let cores: Double?
    let totalMemory: Double?
    let powerState: String?

    enum CodingKeys: String, CodingKey {
        case cores = "cpu_cores", totalMemory = "ram_total_mb", powerState = "power_state"
        case name, cpu = "cpu_usage_percent", memory = "ram_used_mb", timestamp = "created_at"
    }

    init(from decoder: Decoder) throws {
        let row = try decoder.container(keyedBy: CodingKeys.self)
        name = try row.decode(String.self, forKey: .name)
        timestamp = try? row.decode(String.self, forKey: .timestamp)
        powerState = try? row.decode(String.self, forKey: .powerState)
        func measurement(_ key: CodingKeys) -> Double? {
            let number = (try? row.decode(Double.self, forKey: key))
                ?? (try? row.decode(String.self, forKey: key)).flatMap(Double.init)
            guard let number, number.isFinite, number >= 0 else { return nil }
            return number
        }
        cpu = measurement(.cpu)
        memory = measurement(.memory)
        cores = measurement(.cores).flatMap { $0 > 0 && $0.rounded() == $0 ? $0 : nil }
        totalMemory = measurement(.totalMemory).flatMap { $0 > 0 ? $0 : nil }
    }

    var cpuLabel: String? { cpu.map { String(format: "%.1f%%", $0) } }
    var memoryLabel: String? {
        memory.map { $0 >= 1024 ? String(format: "%.1f GiB", $0 / 1024) : String(format: "%.0f MiB", $0) }
    }
}

struct VMResourceLabels {
    let cpu: String?
    let memory: String?
    let timestamp: String?

    init(vm: DashboardVM, sample: VMUsage?) {
        let matching = sample?.name == vm.name ? sample : nil
        let running = ["running", "online"].contains(vm.status?.lowercased() ?? "")
        let live = running && !["off", "suspended"].contains(matching?.powerState ?? "") ? matching : nil
        timestamp = live?.cpu != nil || live?.memory != nil ? live?.timestamp : nil

        let limit = vm.cpuLimit?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cores = Int(limit).flatMap { $0 > 0 ? String($0) : nil }
            ?? matching?.cores.map { String(format: "%.0f", $0) }
        let capacity = cores.map { "\($0) vCPU" } ?? (limit.isEmpty ? nil : limit)
        let parts = [live?.cpuLabel, capacity].compactMap { $0 }
        cpu = parts.isEmpty ? nil : parts.joined(separator: " · ")

        // Guest totals can exclude reserved memory. Prefer the VM's allocation for the denominator.
        let configured = nativeVMMemoryGiB(vm.memoryLimit).flatMap { $0 > 0 ? $0 : nil }
        if let total = configured ?? matching?.totalMemory.map({ $0 / 1024 }) {
            let scale = total < 1 ? 1024.0 : 1.0
            let unit = total < 1 ? "MB" : "GB"
            let size = Self.compact(total * scale)
            let used = live?.memory.map { Self.compact($0 * scale / 1024) + "/" } ?? ""
            memory = "\(used)\(size) \(unit)"
        } else {
            memory = live?.memoryLabel ?? vm.memoryLimit.flatMap { $0.isEmpty ? nil : $0 }
        }
    }

    private static func compact(_ value: Double) -> String {
        if value > 0 && value < 0.1 { return "<0.1" }
        return value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(0...1)))
    }
}
