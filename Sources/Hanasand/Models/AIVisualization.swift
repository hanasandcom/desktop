import Foundation

struct AIVisualization {
    enum Kind: String { case metrics, bars, line, steps, table, drawing, scene3d }
    enum Tone: String { case neutral, positive, warning, negative }
    struct Item {
        let label: String
        let value: Double?
        let detail: String?
        let tone: Tone
    }
    struct Section {
        let kind: Kind
        let title: String?
        let unit: String?
        let items: [Item]
        var graphic: VisualizationGraphic? = nil
    }
    let title: String
    let subtitle: String?
    let sections: [Section]

    private enum Invalid: Error { case payload }

    static func text(_ field: DesktopAIJSONValue?, _ limit: Int) throws -> String? {
        guard let field else { return nil }
        guard case .string(let value) = field, value.utf16.count <= limit,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              value.range(of: #"[<>\x60\p{Cc}\p{Cf}]|://|www\.|\b[\w-]+\.[a-z]{2,}\b|\]\s*\(|mailto:|javascript:|data:|\{\s*""#,
                          options: [.regularExpression, .caseInsensitive]) == nil else { throw Invalid.payload }
        return value
    }

    private static func item(_ row: DesktopAIJSONValue, kind: Kind) throws -> Item {
        guard case .object(let fields) = row,
              fields.keys.allSatisfy(["label", "value", "detail", "tone"].contains),
              let label = try text(fields["label"], 96),
              let tone = Tone(rawValue: try text(fields["tone"], 8) ?? "neutral") else { throw Invalid.payload }
        var value: Double?
        if let field = fields["value"] {
            guard case .number(let number) = field, number.isFinite, abs(number) <= 1e12 else { throw Invalid.payload }
            value = number
        } else if kind != .steps && kind != .table { throw Invalid.payload }
        return Item(label: label, value: value, detail: try text(fields["detail"], 240), tone: tone)
    }

    init(_ artifact: AIArtifact) throws {
        guard artifact.kind == "visualization", let heading = artifact.title,
              let title = try Self.text(.string(heading), 120), let data = artifact.data,
              data.keys.allSatisfy(["version", "subtitle", "sections"].contains),
              data["version"] == .number(1), case .array(let rows)? = data["sections"],
              (1...6).contains(rows.count) else { throw Invalid.payload }
        self.title = title
        subtitle = try Self.text(data["subtitle"], 240)
        var count = 0
        var budget = VisualizationGraphic.Budget()
        sections = try rows.map { row in
            guard case .object(let fields) = row,
                  case .string(let type)? = fields["type"], let kind = Kind(rawValue: type) else { throw Invalid.payload }
            let title = try Self.text(fields["title"], 96)
            if kind == .drawing || kind == .scene3d {
                let graphic = try VisualizationGraphic(kind, fields, budget: &budget)
                return Section(kind: kind, title: title, unit: nil, items: [], graphic: graphic)
            }
            guard fields.keys.allSatisfy(["type", "title", "unit", "items"].contains),
                  case .array(let items)? = fields["items"], (1...24).contains(items.count),
                  count + items.count <= 64 else { throw Invalid.payload }
            count += items.count
            return Section(kind: kind, title: title, unit: try Self.text(fields["unit"], 16),
                           items: try items.map { try Self.item($0, kind: kind) })
        }
    }
}

extension AIArtifact {
    var validatedForChat: AIArtifact? {
        guard kind == "visualization" else { return self }
        guard (try? AIVisualization(self)) != nil else { return nil }
        return AIArtifact(kind: kind, title: title, label: nil, path: nil, url: nil, content: nil, summary: nil, data: data)
    }
}
