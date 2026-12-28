import Cocoa

// Run with the debug Swift executable and Accessibility access on a release Mac.
// Only the process we start receives scroll input. No CDN account is needed.
guard CommandLine.arguments.count == 2 else { fatalError("Pass the debug Hanasand executable") }
let process = Process()
process.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
process.arguments = ["--hanasand-review-route=top-gallery", "--signed-out-review",
                     "--profile-library-scroll", "--profile-library-pages"]
process.environment = ProcessInfo.processInfo.environment.merging(["NSUnbufferedIO": "YES"]) { _, v in v }
let log = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
guard FileManager.default.createFile(atPath: log.path, contents: nil) else { fatalError("Missing test log") }
process.standardOutput = try FileHandle(forWritingTo: log)
try process.run()
let app = AXUIElementCreateApplication(process.processIdentifier)
func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, key as CFString, &value)
    return value
}
func scrollBars(_ element: AXUIElement, depth: Int = 0) -> [AXUIElement] {
    if depth > 18 { return [] }
    if attribute(element, "AXRole") as? String == "AXScrollBar" { return [element] }
    return (attribute(element, "AXChildren") as? [AXUIElement] ?? []).flatMap {
        scrollBars($0, depth: depth + 1)
    }
}
func counts() -> [Int] {
    let lines = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
    return lines.split(separator: "\n").filter { $0.hasPrefix("Gallery automatic page ") }.compactMap {
        $0.split(separator: " ").last.flatMap { Int($0) }
    }
}

func check() -> Bool {
    defer { if process.isRunning { process.terminate() } }
    var bars: [AXUIElement] = []
    for _ in 0..<100 {
        usleep(250_000)
        guard counts() == [61] else { continue }
        if let window = (attribute(app, "AXWindows") as? [AXUIElement])?.first { bars = scrollBars(window) }
        if !bars.isEmpty { break }
    }
    guard let bar = bars.last else {
        print("Expected one automatic page and a scrollable Library. Got", counts())
        print((try? String(contentsOf: log, encoding: .utf8))?.suffix(600) ?? "")
        return false
    }
    sleep(1)
    guard counts() == [61] else { print("Extra pages before scrolling", counts(), (try? String(contentsOf: log, encoding: .utf8))?.suffix(800) ?? ""); return false }
    for expected in [121, 181, 240, 240] {
        let start = (attribute(bar, "AXValue") as? NSNumber)?.doubleValue ?? 1
        for step in (0...24).reversed() {
            let value = NSNumber(value: start * Double(step) / 24)
            guard AXUIElementSetAttributeValue(bar, "AXValue" as CFString, value) == .success
            else { print("Could not reach oldest row"); return false }
            usleep(16_667)
        }
        for _ in 0..<40 {
            usleep(100_000)
            if counts().last == expected { break }
        }
        usleep(500_000)
        guard counts().last == expected else {
            print("Expected", expected, "after scrolling, got", counts())
            print((try? String(contentsOf: log, encoding: .utf8))?.suffix(600) ?? "")
            return false
        }
    }
    process.terminate()
    process.waitUntilExit()
    let sizes = counts()
    print("Loaded counts", sizes)
    return sizes == [61, 121, 181, 240]
}
let passed = check()
try? FileManager.default.removeItem(at: log)
exit(passed ? 0 : 1)
