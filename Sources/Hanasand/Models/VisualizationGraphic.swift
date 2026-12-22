import CoreGraphics
import Foundation

enum VisualizationGraphic: Equatable {
    typealias JSON = DesktopAIJSONValue
    typealias Fields = [String: JSON]
    typealias Vector = SIMD3<Double>

    enum Element: Equatable {
        case path(CGPath, fill: UInt32?, stroke: UInt32?, width: Double)
        case text(String, CGPoint, Double, UInt32?)
    }

    enum Solid: String { case sphere, cone, cylinder, box }
    enum Object: Equatable {
        case solid(Solid, Vector, Vector, Vector, UInt32)
        case mesh([Vector], [UInt32], UInt32)
    }

    case drawing(CGSize, [Element])
    case scene([Object])

    struct Budget {
        var elements = 128, commands = 1024, objects = 96, vertices = 1024, faces = 2048
    }

    private enum Invalid: Error { case field }

    init(_ kind: AIVisualization.Kind, _ fields: Fields, budget: inout Budget) throws {
        if kind == .drawing {
            guard fields.keys.allSatisfy(["type", "title", "width", "height", "elements"].contains) else { throw Invalid.field }
            let w = try Self.number(fields["width"], 1...2048)
            let h = try Self.number(fields["height"], 1...2048)
            guard (0.25...4).contains(w / h) else { throw Invalid.field }
            let elements = try Self.list(fields["elements"], remaining: &budget.elements)
            self = .drawing(CGSize(width: w, height: h), try elements.map { try Self.element($0, budget: &budget) })
        } else {
            guard kind == .scene3d, fields.keys.allSatisfy(["type", "title", "objects"].contains) else { throw Invalid.field }
            let objects = try Self.list(fields["objects"], remaining: &budget.objects)
            self = .scene(try objects.map { try Self.object($0, budget: &budget) })
        }
    }

    private static func list(_ field: JSON?, remaining: inout Int) throws -> [JSON] {
        guard case .array(let values)? = field, !values.isEmpty, values.count <= remaining else { throw Invalid.field }
        remaining -= values.count
        return values
    }

    private static func number(_ field: JSON?, _ range: ClosedRange<Double> = -8192...8192) throws -> Double {
        guard case .number(let n)? = field, n.isFinite, range.contains(n) else { throw Invalid.field }
        return n
    }

    private static func color(_ field: JSON) throws -> UInt32 {
        guard case .string(let hex) = field, hex.utf8.count == 7, hex.first == "#",
              hex.dropFirst().allSatisfy(\.isHexDigit), let rgb = UInt32(hex.dropFirst(), radix: 16) else { throw Invalid.field }
        return rgb
    }

    private static func element(_ value: JSON, budget: inout Budget) throws -> Element {
        guard case .object(let fields) = value else { throw Invalid.field }
        let fill = try fields["fill"].map(color)
        if fields["type"] == .string("text") {
            guard fields.keys.allSatisfy(["type", "text", "size", "x", "y", "fill"].contains),
                  let text = try AIVisualization.text(fields["text"], 96) else { throw Invalid.field }
            let point = try CGPoint(x: number(fields["x"]), y: number(fields["y"]))
            return .text(text, point, try number(fields["size"] ?? .number(16), 4...120), fill)
        }
        let stroke = try fields["stroke"].map(color)
        guard fields["type"] == .string("path"), fill != nil || stroke != nil,
              fields.keys.allSatisfy(["type", "commands", "fill", "stroke", "strokeWidth"].contains) else { throw Invalid.field }
        let commands = try list(fields["commands"], remaining: &budget.commands)
        let path = CGMutablePath()
        for (index, row) in commands.enumerated() {
            guard case .array(let args) = row, case .string(let op)? = args.first, index > 0 || op == "M" else { throw Invalid.field }
            func point(_ i: Int) throws -> CGPoint { try CGPoint(x: number(args[i]), y: number(args[i + 1])) }
            switch (op, args.count) {
            case ("M", 3): path.move(to: try point(1))
            case ("L", 3): path.addLine(to: try point(1))
            case ("Q", 5): path.addQuadCurve(to: try point(3), control: try point(1))
            case ("C", 7): path.addCurve(to: try point(5), control1: try point(1), control2: try point(3))
            case ("Z", 1): path.closeSubpath()
            default: throw Invalid.field
            }
        }
        return .path(path, fill: fill, stroke: stroke, width: try number(fields["strokeWidth"] ?? .number(2), 0.1...32))
    }

    private static func vector(_ field: JSON?) throws -> Vector {
        guard case .array(let a)? = field, a.count == 3 else { throw Invalid.field }
        let values = try a.map { try number($0, -1000...1000) }
        return Vector(values[0], values[1], values[2])
    }

    private static func object(_ value: JSON, budget: inout Budget) throws -> Object {
        guard case .object(let fields) = value, case .string(let type)? = fields["type"],
              let paint = fields["color"] else { throw Invalid.field }
        let rgb = try color(paint)
        if type == "mesh" {
            guard fields.keys.allSatisfy(["type", "vertices", "faces", "color"].contains) else { throw Invalid.field }
            let vertices = try list(fields["vertices"], remaining: &budget.vertices).map { try vector($0) }
            guard vertices.count >= 3 else { throw Invalid.field }
            let faces = try list(fields["faces"], remaining: &budget.faces)
            var indices = [UInt32]()
            for face in faces {
                guard case .array(let triangle) = face, triangle.count == 3, triangle[0] != triangle[1],
                      triangle[1] != triangle[2], triangle[2] != triangle[0] else { throw Invalid.field }
                for index in triangle {
                    let value = try number(index, 0...Double(vertices.count - 1))
                    guard let i = UInt32(exactly: value) else { throw Invalid.field }
                    indices.append(i)
                }
            }
            return .mesh(vertices, indices, rgb)
        }
        guard let solid = Solid(rawValue: type),
              fields.keys.allSatisfy(["type", "position", "rotation", "size", "color"].contains) else { throw Invalid.field }
        let size = try vector(fields["size"])
        guard size.min() > 0 else { throw Invalid.field }
        return .solid(solid, try vector(fields["position"]), size, try fields["rotation"].map { try vector($0) } ?? .zero, rgb)
    }
}
