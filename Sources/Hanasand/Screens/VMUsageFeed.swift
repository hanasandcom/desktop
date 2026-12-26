import SwiftUI

private struct VMSamplesKey: EnvironmentKey {
    static let defaultValue: [String: VMUsage] = [:]
}

extension EnvironmentValues {
    var vmSamples: [String: VMUsage] {
        get { self[VMSamplesKey.self] }
        set { self[VMSamplesKey.self] = newValue }
    }
}

/// One bulk poll per visible inventory, including its detail view.
struct VMUsageFeed: ViewModifier {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var samples: [String: VMUsage] = [:]
    @State private var loadedScope = ""
    let names: [String]

    func body(content: Content) -> some View {
        let scope = model.infrastructureIdentity
        content
            .environment(\.vmSamples, loadedScope == scope ? samples : [:])
            .task(id: scenePhase == .active ? [scope] + names : nil) {
                guard scenePhase == .active, !names.isEmpty, model.hasHanasandAuth, !model.isProfileIdentityImpersonating,
                      !model.isVisualFixture else { return }
                let url = model.settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("vm/metrics")
                let allowed = Set(names)
                while !Task.isCancelled && scope == model.infrastructureIdentity {
                    let rows: [VMUsage]? = try? await model.requestJSON(url, authenticated: true)
                    guard !Task.isCancelled, scope == model.infrastructureIdentity else { return }
                    if let rows {
                        samples = Dictionary(rows.filter { allowed.contains($0.name) }.map { ($0.name, $0) },
                                             uniquingKeysWith: { first, _ in first })
                        loadedScope = scope
                    }
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                }
            }
    }
}
