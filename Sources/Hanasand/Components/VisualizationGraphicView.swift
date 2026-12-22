import SceneKit
import SwiftUI

private func paint(_ rgb: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
}

struct VisualizationGraphicView: View {
    @Environment(\.desktopTheme) private var theme
    let graphic: VisualizationGraphic

    var body: some View {
        switch graphic {
        case .drawing(let bounds, let elements):
            Canvas { context, size in
                let scale = min(size.width / bounds.width, size.height / bounds.height)
                context.translateBy(x: (size.width - bounds.width * scale) / 2, y: (size.height - bounds.height * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                context.clip(to: Path(CGRect(origin: .zero, size: bounds)))
                for element in elements {
                    switch element {
                    case let .text(string, point, size, fill):
                        let color = fill.map { Color(nsColor: paint($0)) } ?? theme.text
                        context.draw(Text(verbatim: string).font(.system(size: size)).foregroundColor(color), at: point, anchor: .topLeading)
                    case let .path(path, fill, stroke, width):
                        if let fill { context.fill(Path(path), with: .color(Color(nsColor: paint(fill)))) }
                        if let stroke {
                            context.stroke(Path(path), with: .color(Color(nsColor: paint(stroke))),
                                           style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
            }
            .aspectRatio(bounds.width / bounds.height, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: 560)
            .accessibilityLabel(elements.compactMap { element -> String? in
                if case .text(let text, _, _, _) = element { return text }
                return nil
            }.joined(separator: ", "))
        case .scene(let objects):
            OrbitScene(objects: objects)
                .frame(maxWidth: .infinity).frame(height: 300)
                .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 12))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .help("Drag to rotate. Double-click to reset.")
                .accessibilityLabel("Interactive 3D model")
        }
    }
}

private struct OrbitScene: NSViewRepresentable {
    let objects: [VisualizationGraphic.Object]
    func makeNSView(context: Context) -> GraphicSceneView { GraphicSceneView(frame: .zero) }
    func updateNSView(_ view: GraphicSceneView, context: Context) { view.display(objects) }
}

final class GraphicSceneView: SCNView {
    private var current = [VisualizationGraphic.Object]()
    private var center = SIMD3<Float>.zero
    private var radius: Float = 1
    private var yaw: Float = 0
    private var pitch: Float = 0

    func display(_ objects: [VisualizationGraphic.Object]) {
        guard objects != current else { return }
        current = objects
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        let scene = SCNScene()
        let model = SCNNode()
        for object in objects { model.addChildNode(Self.node(object)) }
        scene.rootNode.addChildNode(model)
        let bounds = model.boundingSphere
        center = SIMD3<Float>(bounds.center)
        radius = max(Float(bounds.radius), 0.0001)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 40
        camera.camera?.automaticallyAdjustsZRange = true
        scene.rootNode.addChildNode(camera)
        for (type, power) in [(SCNLight.LightType.ambient, 480.0), (.directional, 880.0)] {
            let light = SCNNode()
            light.light = SCNLight()
            light.light?.type = type
            light.light?.intensity = power
            light.eulerAngles = SCNVector3(-0.7, -0.55, 0)
            camera.addChildNode(light)
        }
        self.scene = scene
        pointOfView = camera
        resetOrbit()
    }

    private func resetOrbit() {
        yaw = atan2(4, 7)
        pitch = atan2(3, sqrt(65))
        updateCamera()
    }

    override func layout() {
        super.layout()
        updateCamera()
    }

    private func updateCamera() {
        guard let camera = pointOfView, bounds.width > 0, bounds.height > 0 else { return }
        let aspect = min(1, Float(bounds.width / bounds.height))
        let distance = radius * 1.08 / sin(atan(tan(Float.pi / 9) * aspect))
        let direction = SIMD3<Float>(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
        camera.simdPosition = center + distance * direction
        camera.simdLook(at: center)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { resetOrbit() }
    }

    override func mouseDragged(with event: NSEvent) {
        yaw -= Float(event.deltaX) * 0.012
        pitch = min(1.54, max(-1.54, pitch + Float(event.deltaY) * 0.012))
        updateCamera()
    }

    private static func node(_ object: VisualizationGraphic.Object) -> SCNNode {
        let node = SCNNode()
        let geometry: SCNGeometry
        let rgb: UInt32
        switch object {
        case let .solid(kind, position, size, rotation, color):
            switch kind {
            case .box: geometry = SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)
            case .sphere: geometry = SCNSphere(radius: 0.5)
            case .cylinder: geometry = SCNCylinder(radius: 0.5, height: 1)
            case .cone: geometry = SCNCone(topRadius: 0, bottomRadius: 0.5, height: 1)
            }
            node.simdPosition = SIMD3<Float>(position)
            node.simdScale = SIMD3<Float>(size)
            node.simdEulerAngles = SIMD3<Float>(rotation) * (Float.pi / 180)
            rgb = color
        case let .mesh(vertices, indices, color):
            // Each triangle gets its own normal so sharp edges stay visible.
            var points = [SCNVector3]()
            var normals = [SCNVector3]()
            for i in stride(from: 0, to: indices.count, by: 3) {
                let triangle = indices[i..<(i + 3)].map { vertices[Int($0)] }
                let cross = simd_cross(triangle[1] - triangle[0], triangle[2] - triangle[0])
                guard simd_length_squared(cross) > 0 else { continue }
                let normal = SCNVector3(SIMD3<Float>(simd_normalize(cross)))
                for vertex in triangle {
                    points.append(SCNVector3(SIMD3<Float>(vertex)))
                    normals.append(normal)
                }
            }
            guard !points.isEmpty else { return node }
            let faces = SCNGeometryElement(indices: points.indices.map { UInt32($0) }, primitiveType: .triangles)
            geometry = SCNGeometry(sources: [.init(vertices: points), .init(normals: normals)], elements: [faces])
            rgb = color
        }
        let material = SCNMaterial()
        material.diffuse.contents = paint(rgb)
        material.isDoubleSided = true
        material.lightingModel = .lambert
        geometry.materials = [material]
        node.geometry = geometry
        return node
    }
}
