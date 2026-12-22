import SceneKit
import XCTest
@testable import Hanasand

final class GraphicTests: XCTestCase {
    static let sample = """
    {"kind":"visualization","title":"Road trip","data":{"version":1,"sections":[
      {"type":"drawing","width":480,"height":120,"elements":[
        {"type":"text","text":"Follow the curve","x":16,"y":14},
        {"type":"path","stroke":"#45A6FF","strokeWidth":6,"commands":[
          ["M",20,80],["Q",80,20,160,80],["C",240,140,300,10,430,54]]},
        {"type":"path","fill":"#45A6FF","commands":[["M",416,35],["L",456,64],["L",406,70],["Z"]]}]},
      {"type":"scene3d","objects":[
        {"type":"box","position":[-1,0,0],"size":[3,0.6,1.4],"color":"#D04A3A"},
        {"type":"box","position":[-1,0.55,0],"size":[1.6,0.6,1.2],"color":"#66AACC"},
        {"type":"cylinder","position":[-2,-0.3,0.7],"size":[0.8,0.2,0.8],"rotation":[90,0,0],"color":"#353540"},
        {"type":"cylinder","position":[0,-0.3,0.7],"size":[0.8,0.2,0.8],"rotation":[90,0,0],"color":"#353540"},
        {"type":"cylinder","position":[-2,-0.3,-0.7],"size":[0.8,0.2,0.8],"rotation":[90,0,0],"color":"#353540"},
        {"type":"cylinder","position":[0,-0.3,-0.7],"size":[0.8,0.2,0.8],"rotation":[90,0,0],"color":"#353540"},
        {"type":"sphere","position":[1.5,-0.2,0],"size":[0.8,1,0.8],"color":"#FFA144"},
        {"type":"sphere","position":[1.5,0.5,0],"size":[1,0.9,0.8],"color":"#FFC055"},
        {"type":"cone","position":[1.2,0.93,0],"size":[0.37,0.5,0.32],"color":"#FFAA33"},
        {"type":"cone","position":[1.8,0.93,0],"size":[0.37,0.5,0.32],"color":"#FFAA33"},
        {"type":"sphere","position":[1.32,0.6,0.37],"size":[0.1,0.1,0.1],"color":"#282832"},
        {"type":"sphere","position":[1.68,0.6,0.37],"size":[0.1,0.1,0.1],"color":"#282832"},
        {"type":"mesh","vertices":[[1.43,0.48,0.42],[1.57,0.48,0.42],[1.5,0.4,0.43]],"faces":[[0,2,1]],"color":"#952854"}]},
      {"type":"steps","items":[{"label":"Travel"}]},
      {"type":"drawing","width":30,"height":20,"elements":[{"type":"text","text":"End","x":0,"y":0}]}]}}
    """

    private func decode(_ text: String) throws -> AIVisualization {
        try AIVisualization(JSONDecoder().decode(AIArtifact.self, from: Data(text.utf8)))
    }

    func testInvalidGeometry() {
        for (source, replacement) in [
            ("[0,2,1]", "[0,2,3]"), ("[0,2,1]", "[0,1,1]"), ("[0,2,1]", "[0,1.5,2]"),
            ("#45A6FF", "url(file)"), ("Follow the curve", "<script>"), ("Follow the curve", "https://example.com"),
            ("[90,0,0]", "[1001,0,0]"), ("[3,0.6,1.4]", "[3,0,1.4]"), ("480", "481"),
            (#"["M",20,80]"#, #"["L",20,80]"#), (#"["M",20,80]"#, #"["M",0]"#),
            (#""mesh""#, #""mesh","script":"foo""#), (#""Z""#, #""A""#),
            (#"["M",20,80]"#, Array(repeating: #"["M",0,0]"#, count: 1020).joined(separator: ","))
        ] {
            XCTAssertThrowsError(try decode(Self.sample.replacingOccurrences(of: source, with: replacement)), source)
        }
    }

    @MainActor func testScene() throws {
        _ = NSApplication.shared
        let card = try decode(Self.sample)
        XCTAssertEqual(card.sections.map(\.kind), [.drawing, .scene3d, .steps, .drawing])
        guard case .scene(let objects) = card.sections[1].graphic else { return XCTFail("Missing scene") }
        let view = GraphicSceneView(frame: CGRect(x: 0, y: 0, width: 560, height: 300))
        view.display(objects)
        let model = try XCTUnwrap(view.scene?.rootNode.childNodes.first)
        XCTAssertEqual(model.childNodes.count, 13)
        XCTAssertEqual(model.childNodes.last?.geometry?.firstMaterial?.isDoubleSided, true)
        XCTAssertEqual(model.childNodes.last?.geometry?.elements.first?.primitiveCount, 1)
        let camera = try XCTUnwrap(view.pointOfView)
        let position = camera.simdPosition
        let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged,
                                          mouseCursorPosition: .zero, mouseButton: .left))
        event.setIntegerValueField(.mouseEventDeltaX, value: 40)
        view.mouseDragged(with: try XCTUnwrap(NSEvent(cgEvent: event)))
        XCTAssertNotEqual(position, camera.simdPosition)
        view.display(objects)
        XCTAssertTrue(view.pointOfView === camera)
        XCTAssertTrue(position.x.isFinite)
        if let folder = ProcessInfo.processInfo.environment["VISUALIZATION_OUTPUT"] {
            let bitmap = try NSBitmapImageRep(data: XCTUnwrap(view.snapshot().tiffRepresentation))
            try bitmap?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("scene.png"))
        }
    }
}
