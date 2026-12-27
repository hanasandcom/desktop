import SwiftUI

struct AgentTeam {
    struct Worker: Identifiable {
        let id: Int
        let task: String
        var reply = ""
        var start: Date?
        var end: Date?
        var failed = false
        var tools: [AIToolActivity] = []
    }
    var content: String
    var workers: [Worker] = []

    init(_ message: AIChatMessage) {
        content = message.content
        guard message.role == .assistant else { return }
        var items: [Int: Worker] = [:]
        for row in message.toolActivities {
            let parts = row.id.split(separator: "-")
            guard parts.count == 4, parts[0] == "agent", let id = Int(parts[1]),
                  (1...20).contains(id), let ms = Double(parts[3]), ms.isFinite else { continue }
            var worker = items[id] ?? Worker(id: id, task: row.label)
            switch parts[2] {
            case "start": worker.start = Date(timeIntervalSince1970: ms / 1000)
            case "end":
                worker.end = Date(timeIntervalSince1970: ms / 1000)
                worker.reply = row.reply ?? ""
                worker.failed = row.state == "error"
            case "tool": worker.tools.append(row)
            case "queued": break
            default: continue
            }
            items[id] = worker
        }
        workers = items.values.sorted { $0.id < $1.id }
        guard !workers.isEmpty else { return }
        let text = content as NSString
        let pattern = #"(?m)^(?:\d+\.\s*)?\*\*Agent (\d+):?\*\*:?[ \t]*"#
        guard let matches = try? NSRegularExpression(pattern: pattern).matches(
            in: content, range: NSRange(location: 0, length: text.length)),
            matches.count == workers.count, matches.indices.allSatisfy({
                text.substring(with: matches[$0].range(at: 1)) == String(workers[$0].id)
            }) else { return }
        for i in matches.indices where workers[i].reply.isEmpty {
            let start = NSMaxRange(matches[i].range)
            let stop = i + 1 < matches.count ? matches[i + 1].range.location : text.length
            workers[i].reply = text.substring(with: NSRange(location: start, length: stop - start))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        content = text.substring(to: matches[0].range.location).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct AgentProfiles: View {
    @Environment(\.desktopTheme) var theme
    let team: AgentTeam
    @State private var selected: Int?
    @State private var times = false
    private let symbols = ["cpu", "camera.macro", "circle.hexagongrid", "atom", "hexagon"]
    private let colors: [Color] = [.pink, .mint, .yellow, .cyan, .purple]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: -10) {
                ForEach(team.workers) { worker in
                    Button {
                        times = false
                        selected = worker.id
                    } label: {
                        Image(systemName: symbols[(worker.id - 1) % symbols.count])
                            .foregroundStyle(colors[(worker.id - 1) % colors.count])
                            .frame(width: 40, height: 40)
                            .background(theme.cardRaised, in: Circle())
                            .overlay(Circle().stroke(Color.secondary.opacity(0.5)))
                            .shadow(color: .black.opacity(0.7), radius: 3, x: -3, y: 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Agent \(worker.id)")
                }
                Text("\(team.workers.count) \(team.workers.count == 1 ? "agent" : "agents")")
                    .foregroundStyle(.secondary).padding(.leading, 20)
            }.padding(5)
        }
        .sheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            if let worker = team.workers.first(where: { $0.id == selected }) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("Agent \(worker.id)").font(.headline)
                        Spacer()
                        Button { selected = nil } label: { Image(systemName: "xmark") }
                            .keyboardShortcut(.cancelAction).accessibilityLabel("Close")
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            AIMessageContentView(content: worker.reply, isError: worker.failed, rendersMarkdown: true)
                            if let start = worker.start, let end = worker.end {
                                Button { times.toggle() } label: {
                                    Label(String(format: "%.2fs", end.timeIntervalSince(start)), systemImage: "clock")
                                    if times { Text("\(clock(start)) → \(clock(end))") }
                                }.buttonStyle(.plain).foregroundStyle(.secondary).monospacedDigit()
                            }
                            Divider()
                            Text("Assignment").foregroundStyle(.secondary)
                            Text(worker.task).textSelection(.enabled)
                            ForEach(worker.tools) { tool in Text("\(tool.label) · \(tool.state)") }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding(22).frame(width: 480, height: 360)
            }
        }
    }

    private func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
