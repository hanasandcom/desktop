import XCTest
import SwiftUI
@testable import Hanasand

final class VisualizationTests: XCTestCase {
    // Visualize synthetic weekly orders Mon 12 Tue 18 Wed 15 as a metric total,
    // bar chart, trend line, processing steps and table in one card.
    private let fixture = """
    {"kind":"visualization","title":"Weekly orders","data":{"version":1,"subtitle":"Monday to Wednesday","sections":[
      {"type":"metrics","items":[{"label":"Total","value":45,"tone":"positive"}]},
      {"type":"bars","title":"Daily orders","items":[{"label":"Mon","value":12},{"label":"Tue","value":18},{"label":"Wed","value":15}]},
      {"type":"line","title":"Trend","items":[{"label":"Mon","value":12},{"label":"Tue","value":18},{"label":"Wed","value":15}]},
      {"type":"steps","items":[{"label":"Received"},{"label":"Packed"},{"label":"Shipped"}]},
      {"type":"table","items":[{"label":"Mon","value":12},{"label":"Tue","value":18,"detail":"Peak"},{"label":"Wed","value":15}]}
    ]}}
    """

    @MainActor func testLiveAndReplay() async throws {
        let model = DesktopAgentModel(visualFixture: ())
        model.selectedAIWorkspaceConversationID = "week"
        await model.handleAISocketText("""
        {"type":"prompt_complete","conversationId":"week","assistantMessageId":"answer","artifacts":[\(fixture)]}
        """)
        let answer = try XCTUnwrap(model.aiMessages.last)
        XCTAssertEqual(answer.id, "answer")
        XCTAssertTrue(answer.content.isEmpty)
        let card = try AIVisualization(XCTUnwrap(answer.artifacts.first))
        XCTAssertEqual(card.sections.map(\.kind), [.metrics, .bars, .line, .steps, .table])
        XCTAssertEqual(card.sections[0].items[0].value, 45)
        var chat = DesktopAIConversation(id: "week", ownerId: "test")
        chat.messages = [DesktopAgentModel.workspaceMessage(answer)]
        model.selectAIWorkspaceConversation(chat)
        XCTAssertEqual(model.aiMessages.first?.artifacts, answer.artifacts)
        XCTAssertEqual(model.aiTrace.count, 0)
    }

    func testRejectsUnsafeOrMalformedCards() throws {
        let item = #"{"label":"x","value":0}"#
        let many = Array(repeating: item, count: 25).joined(separator: ",")
        for (before, after) in [
            ("Weekly orders", "<b>html</b>"), ("Weekly orders", "https://example.org"),
            ("Weekly orders", String(repeating: "a", count: 121)), ("Peak", "`code`"),
            ("positive", "fake"), ("45", "1000000000001"), ("45", "null"),
            ("metrics", "script"), (#""version":1"#, #""version":2"#),
            (#""value":45"#, #""value":45,"action":"open""#), (#"{"label":"Received"}"#, many)
        ] {
            let data = Data(fixture.replacingOccurrences(of: before, with: after).utf8)
            XCTAssertNil(try JSONDecoder().decode(AIArtifact.self, from: data).validatedForChat, after)
        }
    }

    @MainActor func testCompactAndFullCardInAllThemes() throws {
        let artifact = try JSONDecoder().decode(AIArtifact.self, from: Data(fixture.utf8))
        let card = try AIVisualization(artifact)
        for preference in [AppearancePreference.obsidian, .graphite, .light] {
            let theme = DesktopTheme(preference: preference, systemScheme: .dark)
            for width: CGFloat in [340, 820] {
                let view = AIVisualizationCard(card: card).environment(\.desktopTheme, theme)
                    .frame(width: width).background(theme.background)
                let image = try XCTUnwrap(ImageRenderer(content: view).nsImage)
                XCTAssertEqual(image.size.width, width)
                XCTAssertGreaterThan(image.size.height, 500)
                if let folder = ProcessInfo.processInfo.environment["VISUALIZATION_OUTPUT"] {
                    let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
                    try bitmap.representation(using: .png, properties: [:])?.write(to:
                        URL(fileURLWithPath: folder).appendingPathComponent("\(preference)-\(Int(width)).png"))
                }
            }
        }
    }
}

private struct VisualizationSurface: View {
    let shortcut: Bool
    @FocusState var focused: Bool
    var body: some View {
        if shortcut {
            DesktopRouteSearchPalette(isPresented: .constant(true), opensChat: true)
        } else {
            AIWorkspace(commandFocused: $focused)
        }
    }
}

extension VisualizationTests {
    @MainActor func testGraphicWindows() async throws {
        let input = ProcessInfo.processInfo.environment["GRAPHIC_SAMPLE"]
        let sample = try input.map { try String(contentsOfFile: $0, encoding: .utf8) } ?? GraphicTests.sample
        try await renderWindows(sample, prefix: "graphic-")
    }

    @MainActor func testChatAndShortcutWindows() async throws {
        let input = ProcessInfo.processInfo.environment["VISUALIZATION_SAMPLE"]
        let sample = try input.map { try String(contentsOfFile: $0, encoding: .utf8) } ?? fixture
        try await renderWindows(sample, prefix: "")
    }

    @MainActor private func renderWindows(_ sample: String, prefix: String) async throws {
        let model = DesktopAgentModel(visualFixture: ())
        model.selectedAIWorkspaceConversationID = "week"
        await model.handleAISocketText("""
        {"type":"prompt_complete","conversationId":"week","assistantMessageId":"answer","artifacts":[\(sample)]}
        """)
        let answer = try XCTUnwrap(model.aiMessages.last)
        XCTAssertEqual(answer.id, "answer")
        XCTAssertTrue(answer.content.isEmpty)
        let card = try AIVisualization(XCTUnwrap(answer.artifacts.first))
        if prefix.isEmpty {
            XCTAssertEqual(card.sections.map(\.kind), [.metrics, .bars, .line, .steps, .table])
            XCTAssertEqual(card.sections[0].items[0].value, 45)
        } else {
            XCTAssertTrue(card.sections.contains { $0.graphic != nil })
        }
        let theme = DesktopTheme(preference: .graphite, systemScheme: .dark)
        _ = NSApplication.shared
        for shortcut in [false, true] {
            if shortcut {
                var chat = DesktopAIConversation(id: "week", ownerId: "test")
                chat.messages = [DesktopAgentModel.workspaceMessage(answer)]
                model.selectAIWorkspaceConversation(chat)
            }
            let content = VisualizationSurface(shortcut: shortcut).environmentObject(model)
                .environment(\.desktopTheme, theme).frame(width: shortcut ? 740 : 1050, height: 820)
                .background(theme.background)
            let host = NSHostingView(rootView: content)
            let window = NSWindow(contentRect: CGRect(x: -5000, y: -5000, width: shortcut ? 740 : 1050, height: 820),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            let capture = ProcessInfo.processInfo.environment["GRAPHIC_WINDOW_CAPTURE"]
            if capture != nil { window.center() }
            window.orderFrontRegardless()
            defer { window.orderOut(nil) }
            try await Task.sleep(for: .milliseconds(350))
            host.layoutSubtreeIfNeeded()
            if let capture {
                // AppKit's bitmap cache omits the SceneKit Metal layer. Capture only this test window.
                if shortcut && !prefix.isEmpty {
                    func findScene(_ view: NSView) -> GraphicSceneView? {
                        if let scene = view as? GraphicSceneView { return scene }
                        for child in view.subviews {
                            if let scene = findScene(child) { return scene }
                        }
                        return nil
                    }
                    if let scene = findScene(host) {
                        let scroll = try XCTUnwrap(scene.enclosingScrollView)
                        let document = try XCTUnwrap(scroll.documentView)
                        let rect = scene.convert(scene.bounds, to: document)
                        document.scroll(NSPoint(x: 0, y: max(0, rect.minY - 4)))
                        try await Task.sleep(for: .milliseconds(350))
                    }
                }
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                let filename = shortcut ? "shortcut.png" : "chat.png"
                process.arguments = ["-x", "-o", "-l", String(window.windowNumber), capture + "/" + filename]
                try process.run()
                process.waitUntilExit()
                XCTAssertEqual(process.terminationStatus, 0)
            }
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let bytes = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            XCTAssertGreaterThan(bytes.count, 5000)
            if let folder = ProcessInfo.processInfo.environment["VISUALIZATION_OUTPUT"] {
                try bytes.write(to: URL(fileURLWithPath: folder).appendingPathComponent(prefix + (shortcut ? "shortcut.png" : "chat.png")))
            }
        }
    }
}
