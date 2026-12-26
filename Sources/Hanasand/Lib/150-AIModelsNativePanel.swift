import SwiftUI

#if DEBUG
private enum AIMetricsFixtureKey: EnvironmentKey {
    static let defaultValue: AIMetricsSnapshot? = nil
}

extension EnvironmentValues {
    var aiMetricsFixture: AIMetricsSnapshot? {
        get { self[AIMetricsFixtureKey.self] }
        set { self[AIMetricsFixtureKey.self] = newValue }
    }
}
#endif

struct AIModelsNativePanel: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme

    var body: some View {
        AIMetricsNativeContent(model: model, settings: model.settings, theme: theme)
    }
}

private struct AIMetricsNativeContent: View {
    @ObservedObject var model: DesktopAgentModel
    @StateObject private var metrics: AIMetricsClient
    let settings: HanasandDesktopSettings
    let theme: DesktopTheme
    #if DEBUG
    @Environment(\.aiMetricsFixture) private var fixture
    #endif
    @State private var draft = ""
    private let columns = [GridItem(.adaptive(minimum: 270), spacing: 12, alignment: .top)]
    init(model: DesktopAgentModel, settings: HanasandDesktopSettings, theme: DesktopTheme) {
        self.model = model; self.settings = settings; self.theme = theme
        _metrics = StateObject(wrappedValue: AIMetricsClient(settings: settings))
    }
    private var busy: Bool { metrics.promptPhase == .connecting || metrics.promptPhase == .running }
    private var live: Bool { metrics.hasLiveSnapshot }
    private var hasData: Bool {
        !metrics.state.clients.isEmpty || hasEconomics || !(metrics.state.containers?.items.isEmpty ?? true)
    }
    private var hasEconomics: Bool {
        guard let economics = metrics.state.economics else { return false }
        return economics.firstOutputP50 != nil || economics.firstOutputP95 != nil ||
            (economics.sampleCount ?? 0) > 0 || economics.queue.contains {
                ["queued", "running"].contains($0.status.lowercased()) && $0.count != 0
            }
    }
    private var connectionLabel: String {
        if live { return metrics.state.clients.isEmpty ? "No connected clients" : "Connected" }
        if metrics.state.liveState == "Connecting" || metrics.state.loading { return "Connecting…" }
        return "Disconnected"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(LocalizedStringKey(connectionLabel), systemImage: live ? "desktopcomputer" : "network.slash")
                if live, let viewers = metrics.state.participants, viewers > 0 {
                    Text("\(viewers) viewers").foregroundStyle(theme.textSecondary)
                }
                Spacer()
                if metrics.state.loading { ProgressView().controlSize(.small) }
                Button(live ? "Refresh" : "Retry", systemImage: "arrow.clockwise") {
                    if !model.isVisualFixture { metrics.refresh(manual: true) }
                }
                .disabled(metrics.state.loading || busy)
            }
            if hasData {
                if !live {
                    Text("Live updates paused. Showing the last available readings.")
                        .font(.caption).foregroundStyle(theme.textSecondary)
                } else if !metrics.state.errors.isEmpty {
                    Text("Some readings could not be refreshed.").font(.caption).foregroundStyle(theme.textSecondary)
                }
                if !metrics.state.clients.isEmpty {
                    summaryGrid
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                        ForEach(metrics.state.clients) { client in clientCard(client) }
                    }
                }
                if hasEconomics, let economics = metrics.state.economics { economicsCard(economics) }
                if let data = metrics.state.containers, !data.items.isEmpty { containersCard(data) }
            }
            if metrics.canTest(metrics.selectedClient) || busy || metrics.promptPhase == .uncertain ||
                !metrics.promptOutput.isEmpty || !metrics.promptError.isEmpty {
                promptCard
            }
        }
        .padding(.vertical, 10)
        .onAppear { if !model.isVisualFixture { metrics.start() } }
        .onDisappear { metrics.stop() }
        .onChange(of: settings) { old, new in
            guard !model.isVisualFixture else { return }
            if AIMetricsClient.scopeKey(old) != AIMetricsClient.scopeKey(new) { draft = "" }
            metrics.update(settings: new)
        }
        .onChange(of: metrics.promptPhase) { _, phase in
            if phase == .completed { draft = "" }
        }
        #if DEBUG
        .onChange(of: fixture, initial: true) { _, value in
            if model.isVisualFixture { metrics.displayFixture(value ?? AIMetricsSnapshot()) }
        }
        #endif
    }

    private var summaryGrid: some View {
        let summary = AIMetricSummary(clients: metrics.state.clients)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], alignment: .leading) {
            if let ram = summary.ramLoad { metricCard("RAM load", metric(ram * 100, suffix: "%", decimals: 0)) }
            if let cpu = summary.cpuLoad { metricCard("CPU load", metric(cpu * 100, suffix: "%", decimals: 0)) }
            if let gpu = summary.gpuLoad { metricCard("GPU load", metric(gpu * 100, suffix: "%", decimals: 0)) }
            if let rate = summary.throughput { metricCard("Throughput", metric(rate, suffix: " TPS")) }
            if let active = summary.activeRequests, let available = summary.availableRequests, (summary.laneCount ?? 0) > 0 {
                metricCard("Lane capacity", joined([
                    metric(active, suffix: " active", decimals: 0), metric(available, suffix: " available", decimals: 0),
                    metric(summary.maximumRequests, suffix: " max", decimals: 0)
                ]))
            }
            if totalWatts != nil || totalKWh != nil {
                metricCard("GPU energy", joined([metric(totalWatts, suffix: " W"), metric(totalKWh, suffix: " kWh monthly")]))
            }
        }
    }

    private func joined(_ fields: [String]) -> String {
        fields.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var totalWatts: Double? { sum(metrics.state.clients.map(\.watts)) }
    private var totalKWh: Double? { sum(metrics.state.clients.map(\.monthlyKwh)) }
    private func sum(_ values: [Double?]) -> Double? { guard !values.isEmpty, values.allSatisfy({ $0 != nil }) else { return nil }; return values.compactMap { $0 }.reduce(0, +) }
    private func metric(_ value: Double?, suffix: String = "", decimals: Int = 1) -> String { value.map { String(format: "%.*f%@", decimals, $0, suffix) } ?? "" }
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View { VStack(alignment: .leading, spacing: 10, content: content).padding(14).frame(maxWidth: .infinity, alignment: .leading).background(theme.card).clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.divider, lineWidth: 1)) }
    private func metricCard(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(title)).font(.caption).foregroundStyle(theme.textSecondary)
            Text(value).font(.headline).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func clientCard(_ client: AIMetricClient) -> some View {
        card {
            HStack {
                Text(client.displayName.isEmpty ? client.name : client.displayName).font(.headline)
                if live, let status = client.model.status {
                    Text(status).font(.caption).foregroundStyle(theme.textSecondary)
                }
            }
            Text(joined([client.modelId, client.profile])).font(.caption).textSelection(.enabled)
            let throughput = joined([
                metric(client.model.tps, suffix: " TPS"),
                client.model.generatedTokens.map { "\($0) tokens" } ?? "",
                client.model.contextTokens.map { "\($0) context" } ?? "",
                client.model.contextMaxTokens.map { "\($0) max" } ?? ""
            ])
            if !throughput.isEmpty { Text(throughput).font(.caption) }
            if let error = client.model.lastError, !error.isEmpty { NativeNotice(message: error, title: "Last model error") }
            ForEach(Array([("RAM", client.ram), ("CPU", client.cpu), ("GPU", client.gpu)].enumerated()), id: \.offset) { _, group in
                if let sensors = group.1, !sensors.isEmpty {
                    Text(joined(sensors.map { sensor in
                        joined([sensor.name.isEmpty ? group.0 : sensor.name,
                                metric(sensor.load.map { $0 * 100 }, suffix: "%", decimals: 0),
                                metric(sensor.temperatureC, suffix: "°C")])
                    })).font(.caption)
                }
            }
            ForEach(client.lanes ?? []) { lane in
                Text(joined([lane.label, lane.model.isEmpty ? lane.gpuName : lane.model,
                             metric(lane.active, suffix: " active", decimals: 0),
                             metric(lane.queued, suffix: " queued", decimals: 0), metric(lane.watts, suffix: " W")]))
                    .font(.caption)
            }
            if metrics.canTest(client.name) {
                Button(metrics.selectedClient == client.name ? "Selected for prompt test" : "Select for prompt test") {
                    metrics.select(client.name)
                }.disabled(busy)
            }
        }
    }

    private func economicsCard(_ data: AIMetricEconomics) -> some View {
        card {
            Text("Response timing and queue").font(.headline)
            let timing = joined([
                metric(data.windowDays, suffix: " days", decimals: 0),
                data.firstOutputP50.map { "P50 " + metric($0, suffix: " ms") } ?? "",
                data.firstOutputP95.map { "P95 " + metric($0, suffix: " ms") } ?? "",
                metric(data.sampleCount, suffix: " samples", decimals: 0)
            ])
            if !timing.isEmpty { Text(timing).font(.caption) }
            ForEach(data.queue.filter { ["queued", "running"].contains($0.status.lowercased()) && $0.count != 0 }) { row in
                Text(joined([row.status, metric(row.count, decimals: 0), row.lane, row.model, row.kind])).font(.caption)
            }
        }
    }

    private func containersCard(_ data: AIMetricContainers) -> some View {
        card {
            Text("AI container health").font(.headline)
            if !data.unavailable.isEmpty { Text(data.unavailable).font(.caption) }
            ForEach(data.items) { item in
                Text(joined([item.name, item.health, item.image, item.status])).font(.caption).textSelection(.enabled)
            }
        }
    }

    private var promptCard: some View { card {
        Text("Prompt test · \(metrics.selectedClient)").font(.headline)
        if metrics.canTest(metrics.selectedClient) {
            TextField("Prompt (up to 8,000 characters)", text: $draft, axis: .vertical)
                .lineLimit(3...7).textFieldStyle(.roundedBorder).disabled(busy)
            Button("Test selected model") {
                if !model.isVisualFixture { metrics.send(draft) }
            }
            .disabled(busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        if busy { Button("Stop") { metrics.cancelPrompt() } }
        if !metrics.promptError.isEmpty { NativeNotice(message: metrics.promptError, title: metrics.promptPhase == .uncertain ? "Review required" : "Prompt test") }
        if !metrics.promptOutput.isEmpty { Text(metrics.promptOutput).font(.system(.body, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10).background(theme.accentSoft).clipShape(RoundedRectangle(cornerRadius: 8)) }
        if metrics.promptPhase == .uncertain { Text("Refresh all telemetry successfully to clear this review gate. A sent prompt is never retried automatically.").font(.caption).foregroundStyle(theme.textTertiary) }
    } }
}
