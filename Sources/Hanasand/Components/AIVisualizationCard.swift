import Charts
import SwiftUI

struct AIVisualizationCard: View {
    @Environment(\.desktopTheme) private var theme
    let card: AIVisualization

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: card.title).font(.title3.bold())
            if let subtitle = card.subtitle {
                Text(verbatim: subtitle).foregroundStyle(theme.textSecondary)
            }
            ForEach(card.sections.indices, id: \.self) { index in
                if index > 0 { Divider().overlay(theme.divider) }
                VisualizationSection(section: card.sections[index])
            }
        }
        .foregroundStyle(theme.text)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.surfaceBorder))
    }
}

private struct VisualizationSection: View {
    @Environment(\.locale) private var locale
    @Environment(\.desktopTheme) private var theme
    let section: AIVisualization.Section
    @State private var selection: Int?

    private func color(_ item: AIVisualization.Item) -> Color {
        switch item.tone {
        case .neutral: theme.accent
        case .positive: theme.success
        case .warning: theme.warning
        case .negative: theme.danger
        }
    }

    private func amount(_ item: AIVisualization.Item) -> String {
        guard let value = item.value else { return "" }
        return value.formatted(.number.locale(locale).precision(.significantDigits(1...12))) + (section.unit.map { " " + $0 } ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let title = section.title { Text(verbatim: title).font(.headline) }
            switch section.kind {
            case .drawing, .scene3d:
                if let graphic = section.graphic {
                    VisualizationGraphicView(graphic: graphic)
                }
            case .metrics:
                LazyVGrid(columns: [GridItem(section.items.count == 1 ? .flexible() : .adaptive(minimum: 130), spacing: 8)], alignment: .leading) {
                    ForEach(section.items.indices, id: \.self) { index in
                        let item = section.items[index]
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: item.label).foregroundStyle(theme.textSecondary)
                            Text(verbatim: amount(item)).font(.title2.bold()).foregroundStyle(color(item))
                                .minimumScaleFactor(0.65)
                            detail(item)
                        }
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            case .bars, .line:
                plot
                DisclosureGroup("Data") { rows }
            case .steps, .table:
                rows
            }
        }
    }

    @ViewBuilder private func detail(_ item: AIVisualization.Item) -> some View {
        if let detail = item.detail {
            Text(verbatim: detail).font(.callout).foregroundStyle(theme.textSecondary)
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(section.items.indices, id: \.self) { index in
                let item = section.items[index]
                if index > 0 { Divider().overlay(theme.divider) }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if section.kind == .steps {
                        Text(String(index + 1)).font(.caption.bold()).foregroundStyle(color(item))
                            .frame(width: 22, height: 22).background(color(item).opacity(0.13), in: Circle())
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: item.label).fontWeight(.medium)
                        detail(item)
                    }
                    Spacer(minLength: 0)
                    if item.value != nil {
                        Text(verbatim: amount(item)).monospacedDigit().foregroundStyle(color(item))
                    }
                }
            }
        }
    }

    private var plot: some View {
        VStack(alignment: .leading, spacing: 6) {
            Chart(section.items.indices, id: \.self) { index in
                let item = section.items[index]
                let x = PlottableValue.value(locale.desktopText("Item"), index)
                let y = PlottableValue.value(section.unit ?? locale.desktopText("Value"), item.value ?? 0)
                if section.kind == .bars {
                    BarMark(x: x, y: y, width: .fixed(min(42, 190 / CGFloat(section.items.count)))).foregroundStyle(color(item)).cornerRadius(4)
                        .opacity(selection == nil || selection == index ? 1 : 0.5)
                } else {
                    LineMark(x: x, y: y).foregroundStyle(theme.accent).lineStyle(StrokeStyle(lineWidth: 2.5))
                    PointMark(x: x, y: y).foregroundStyle(color(item)).symbolSize(selection == index ? 85 : 38)
                }
            }
            .chartXScale(domain: -0.5...(Double(section.items.count) - 0.5))
            .chartXAxis {
                AxisMarks(values: Array(section.items.indices)) { mark in
                    if let index = mark.as(Int.self), section.items.indices.contains(index) {
                        AxisValueLabel { Text(verbatim: section.items[index].label).lineLimit(1).foregroundStyle(theme.textSecondary) }
                    }
                }
            }
            .chartYAxis {
                AxisMarks { _ in
                    AxisGridLine().foregroundStyle(theme.divider)
                    AxisValueLabel().foregroundStyle(theme.textSecondary)
                }
            }
            .chartXSelection(value: $selection)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Color.clear.contentShape(Rectangle())
                        .onContinuousHover { phase in
                            guard case .active(let location) = phase, let frame = proxy.plotFrame else {
                                selection = nil
                                return
                            }
                            selection = proxy.value(atX: location.x - geometry[frame].minX, as: Int.self)
                        }
                        .onTapGesture { point in
                            guard let frame = proxy.plotFrame else { return }
                            selection = proxy.value(atX: point.x - geometry[frame].minX, as: Int.self)
                        }
                }
            }
            .frame(height: 158)
            let index = selection.flatMap { section.items.indices.contains($0) ? $0 : nil } ?? (section.items.count - 1)
            let item = section.items[index]
            Text(verbatim: item.label + " · " + amount(item)).fontWeight(.semibold).foregroundStyle(color(item))
            detail(item)
        }
    }
}
