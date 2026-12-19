import SwiftUI

struct DesktopMarkdownBlock: View {
    let block: PublicArticleMarkdownBlock
    let theme: DesktopTheme
    let foreground: Color

    @ViewBuilder var body: some View {
        switch block {
        case let .heading(level, value):
            Text(DesktopMarkdownBlock.inline(value))
                .font(.system(size: headingSize(level), weight: .semibold))
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        case let .paragraph(value):
            Text(DesktopMarkdownBlock.inline(value))
                .font(.system(size: 14))
                .foregroundStyle(foreground)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        case let .bullet(value):
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Circle().fill(theme.accent).frame(width: 5, height: 5)
                Text(DesktopMarkdownBlock.inline(value))
                    .font(.system(size: 14))
                    .foregroundStyle(foreground)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(.leading, 8)
        case let .orderedList(start, items):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Text("\(orderedListNumber(start: start, offset: index)).")
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.accent)
                            .frame(minWidth: 22, alignment: .trailing)
                        if let checked = item.checked {
                            Image(systemName: checked ? "checkmark.square.fill" : "square")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(checked ? theme.accent : theme.textTertiary)
                                .accessibilityHidden(true)
                        }
                        Text(DesktopMarkdownBlock.inline(item.text))
                            .font(.system(size: 14))
                            .foregroundStyle(foreground)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(item.checked.map { "Task \($0 ? "completed" : "not completed"): \(item.text)" } ?? "\(orderedListNumber(start: start, offset: index)). \(item.text)")
                }
            }
            .padding(.leading, 8)
        case let .task(checked, value):
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(checked ? theme.accent : theme.textTertiary)
                    .accessibilityHidden(true)
                Text(DesktopMarkdownBlock.inline(value))
                    .font(.system(size: 14))
                    .foregroundStyle(foreground)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(.leading, 8)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Task \(checked ? "completed" : "not completed"): \(value)")
        case let .table(headers, alignments, rows):
            PublicArticleMarkdownTable(headers: headers, alignments: alignments, rows: rows, theme: theme, foreground: foreground)
        case let .quote(value):
            Text(DesktopMarkdownBlock.inline(value))
                .font(.system(size: 14, weight: .regular, design: .serif))
                .foregroundStyle(foreground)
                .padding(.leading, 12)
                .overlay(alignment: .leading) { Rectangle().fill(theme.accent).frame(width: 3) }
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        case let .code(value):
            Text(value)
                .font(.system(size: 12, weight: .regular, design: .monospaced))
                .foregroundStyle(theme.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(theme.field)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        case .divider:
            Divider()
        }
    }


    static func inline(_ markdown: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
    }

    private func orderedListNumber(start: Int, offset: Int) -> Int {
        let (number, overflow) = start.addingReportingOverflow(offset)
        return overflow ? Int.max : number
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: 24
        case 2: 20
        case 3: 17
        default: 15
        }
    }
}

private struct PublicArticleMarkdownTable: View {
    let headers: [String]
    let alignments: [PublicArticleTableAlignment]
    let rows: [[String]]
    let theme: DesktopTheme
    let foreground: Color

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(headers.indices, id: \.self) { index in
                    cell(headers[index], column: index, heading: true, row: -1)
                }
            }
            ForEach(rows.indices, id: \.self) { rowIndex in
                GridRow {
                    ForEach(headers.indices, id: \.self) { columnIndex in
                        cell(rows[rowIndex][columnIndex], column: columnIndex, heading: false, row: rowIndex)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.card)
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(theme.divider, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .contain)
    }

    private func cell(_ value: String, column: Int, heading: Bool, row: Int) -> some View {
        let alignment = alignments[column]
        let textAlignment: TextAlignment
        let frameAlignment: Alignment
        switch alignment {
        case .leading:
            textAlignment = .leading
            frameAlignment = .leading
        case .center:
            textAlignment = .center
            frameAlignment = .center
        case .trailing:
            textAlignment = .trailing
            frameAlignment = .trailing
        }
        return Text(DesktopMarkdownBlock.inline(value))
            .font(.system(size: heading ? 12 : 13, weight: heading ? .bold : .regular))
            .foregroundStyle(heading ? theme.text : foreground)
            .multilineTextAlignment(textAlignment)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: frameAlignment)
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(heading ? theme.cardRaised : (row.isMultiple(of: 2) ? theme.card : theme.field.opacity(0.45)))
            .overlay(alignment: .trailing) { Rectangle().fill(theme.divider).frame(width: 0.5) }
            .overlay(alignment: .bottom) { Rectangle().fill(theme.divider).frame(height: 0.5) }
            .accessibilityLabel(heading ? value : "\(headers[column]): \(value)")
            .textSelection(.enabled)
    }

}
