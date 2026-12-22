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
    private var samples = [SIMD3<Float>]()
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
        // Fit actual mesh points and transformed primitive bounds, excluding the shadow.
        samples = zip(objects, model.childNodes).flatMap { object, node -> [SIMD3<Float>] in
            if case .mesh(let vertices, let indices, _) = object {
                return Set(indices).map { SIMD3<Float>(vertices[Int($0)]) }
            }
            return (0..<8).map { i in
                let corner = SIMD3<Float>(i & 1 == 0 ? -0.5 : 0.5, i & 2 == 0 ? -0.5 : 0.5, i & 4 == 0 ? -0.5 : 0.5)
                return node.simdConvertPosition(corner, to: model)
            }
        }
        addGroundShadow(to: scene.rootNode)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 26
        camera.camera?.automaticallyAdjustsZRange = true
        scene.rootNode.addChildNode(camera)
        func studioLight(_ type: SCNLight.LightType, _ power: CGFloat, _ x: CGFloat, _ y: CGFloat, _ color: NSColor) {
            let light = SCNNode()
            light.light = SCNLight()
            light.light?.type = type
            light.light?.intensity = power
            light.light?.color = color
            light.eulerAngles = SCNVector3(x, y, 0)
            camera.addChildNode(light)
        }
        studioLight(.ambient, 360, 0, 0, .white)
        studioLight(.directional, 840, -0.75, -0.65, NSColor(srgbRed: 1, green: 0.96, blue: 0.91, alpha: 1))
        studioLight(.directional, 310, -0.15, 1.1, NSColor(srgbRed: 0.79, green: 0.89, blue: 1, alpha: 1))
        studioLight(.directional, 740, -0.45, 2.7, .white)
        self.scene = scene
        pointOfView = camera
        resetOrbit()
    }

    private func addGroundShadow(to root: SCNNode) {
        guard let first = samples.first else { return }
        let low = samples.reduce(first) { simd_min($0, $1) }
        let high = samples.reduce(first) { simd_max($0, $1) }
        let span = high - low
        let width = max(span.x, radius * 0.12)
        let depth = max(span.z, radius * 0.12)
        let plane = SCNPlane(width: CGFloat(width * 1.65), height: CGFloat(depth * 1.75))
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.writesToDepthBuffer = false
        material.diffuse.contents = NSImage(size: NSSize(width: 256, height: 256), flipped: false) { rect in
            let middle = NSPoint(x: rect.midX, y: rect.midY)
            NSGradient(colors: [NSColor.black.withAlphaComponent(0.6), NSColor.black.withAlphaComponent(0.32),
                                NSColor.black.withAlphaComponent(0)])?.draw(fromCenter: middle, radius: 0, toCenter: middle, radius: 128, options: [])
            return true
        }
        plane.materials = [material]
        let shadow = SCNNode(geometry: plane)
        shadow.simdPosition = SIMD3((low.x + high.x) / 2, low.y - radius * 0.002, (low.z + high.z) / 2)
        shadow.simdEulerAngles.x = -.pi / 2
        root.addChildNode(shadow)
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
        let aspect = Float(bounds.width / bounds.height)
        let direction = SIMD3<Float>(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
        let right = SIMD3<Float>(cos(yaw), 0, -sin(yaw))
        let up = simd_cross(direction, right)
        let halfHeight = tan(Float.pi * 13 / 180)
        // Fit both sides of the perspective frustum independently so asymmetric scenes stay centered.
        func fit(_ axis: SIMD3<Float>, slope: Float) -> (offset: Float, distance: Float) {
            var low = Float.infinity
            var high = -Float.infinity
            for point in samples {
                let delta = point - center
                let depth = simd_dot(delta, direction) * slope
                let projected = simd_dot(delta, axis)
                low = min(low, projected - depth)
                high = max(high, projected + depth)
            }
            return ((high + low) / 2, (high - low) / (2 * slope))
        }
        guard !samples.isEmpty else { return }
        let horizontal = fit(right, slope: halfHeight * aspect / 1.14)
        let vertical = fit(up, slope: halfHeight / 1.18)
        let target = center + right * horizontal.offset + up * vertical.offset
        let distance = max(radius * 0.1, horizontal.distance, vertical.distance)
        camera.simdPosition = target + distance * direction
        camera.simdLook(at: target)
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
        material.lightingModel = .blinn
        material.specular.contents = NSColor(white: 0.3, alpha: 1)
        material.shininess = 0.42
        geometry.materials = [material]
        node.geometry = geometry
        return node
    }
}
