import SwiftUI

struct ApplicationManager: View {
    let owner: String
    let conversation: String
    @EnvironmentObject private var desktop: DesktopAgentModel
    @Environment(\.dismiss) private var dismiss
    @State private var inventory: ApplicationReleases?
    @State private var chosen = ""
    @State private var previous = ""
    @State private var phrase = ""
    @State private var busy = false
    @State private var notice = ""
    @State private var confirm = false

    private var apps: [ApplicationRelease] { inventory?.active(in: conversation) ?? [] }
    private var current: ApplicationRelease? { apps.first { $0.id == chosen } }
    private var authorized: Bool {
        desktop.settings.userID == owner && desktop.settings.impersonationToken.isEmpty
            && desktop.settings.impersonatingUserID.isEmpty && !desktop.settings.authToken.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Manage applications").font(.title2.bold())
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await refresh() } }.disabled(busy || !authorized)
                Button("Done") { dismiss() }.disabled(busy)
            }
            if !authorized {
                Text("Return to the original account to manage this application.")
            } else {
                if !apps.isEmpty {
                    Picker("Running application", selection: Binding(get: { chosen }, set: {
                        chosen = $0; previous = ""; phrase = ""; notice = ""
                    })) {
                        ForEach(apps) { app in
                            Text("\(app.service_name) · \(app.vm_name) · \(app.environment)").tag(app.id)
                        }
                    }
                    .disabled(busy)
                    if let current { releaseView(current) }
                } else if inventory != nil {
                    Text("No guarded release in this conversation. Deploy a private service with a health check to enable rollback.")
                }
                if !notice.isEmpty { Text(notice).foregroundStyle(.secondary).textSelection(.enabled) }
                HStack {
                    Link("Service investigations", destination: URL(string: "https://hanasand.com/agent-activity")!)
                    Link("Approval and recovery settings", destination: URL(string: "https://hanasand.com/deployments#release-controls")!)
                }
            }
        }
        .padding(22).frame(width: 580, alignment: .leading)
        .interactiveDismissDisabled(busy)
        .task { await refresh() }
    }

    @ViewBuilder private func releaseView(_ app: ApplicationRelease) -> some View {
        let targets = inventory?.releases.filter(app.accepts) ?? []
        VStack(alignment: .leading, spacing: 8) {
            Text("\(app.repo) · \(app.branch)").font(.headline)
            Text("Current revision \(app.revision)").font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            Text("Deployed \(app.created_at)").foregroundStyle(.secondary)
            if let watch = inventory?.watches?.first(where: { $0.release_id == app.id }) {
                Text("Branch monitoring · \(watch.state)")
                if let pending = watch.pending { Text("Awaiting approval · \(pending)") }
            }
            if let rule = inventory?.rollbacks?.first(where: { $0.deployment == app.deployment_id }) {
                Text("Automatic rollback · \(rule.state) · Expires \(rule.expires)")
            }
            Button("Check live container health") { Task { await verify(app) } }
            Divider()
            if targets.isEmpty {
                Text("No previous image matches this VM, environment, branch and configuration.")
            } else {
                Picker("Restore image", selection: $previous) {
                    Text("Choose a compatible release").tag("")
                    ForEach(targets) { target in
                        Text("\(target.created_at) · \(target.revision.prefix(12)) · \(target.image.prefix(19))").tag(target.id)
                    }
                }.onChange(of: previous) { _, _ in phrase = "" }
                if let target = targets.first(where: { $0.id == previous }) {
                    Text("Restore revision \(target.revision)").font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    Text("This replaces the running image and can interrupt requests. Database and disk changes remain.")
                    TextField("Type \(app.confirmation) to confirm", text: $phrase).textFieldStyle(.roundedBorder)
                    Button("Review rollback…", role: .destructive) { confirm = true }.disabled(phrase != app.confirmation)
                        .alert("Roll back \(app.service_name) on \(app.vm_name)?", isPresented: $confirm) {
                            Button("Restore image", role: .destructive) { Task { await restore(app, target) } }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("\(app.environment) · \(app.revision.prefix(12)) → \(target.revision.prefix(12)). This changes the live service.")
                        }
                }
            }
        }.disabled(busy)
    }

    @MainActor private func refresh() async {
        guard authorized, !busy else { return }
        busy = true
        defer { busy = false }
        notice = ""; previous = ""; phrase = ""; inventory = nil
        do {
            let client = try DesktopAIWorkspaceClient(settings: desktop.settings)
            inventory = try await client.applicationReleases()
            if current == nil { chosen = apps.first?.id ?? "" }
        } catch { notice = "Release inventory unavailable. Check your connection and refresh." }
    }

    @MainActor private func verify(_ app: ApplicationRelease) async {
        guard authorized, current == app, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let client = try DesktopAIWorkspaceClient(settings: desktop.settings)
            let result = try await client.applicationHealth(app)
            notice = "\(app.service_name) · \(result.state) · \(result.checkedAt) · \(result.streak) consecutive failures · \(result.restarts) restarts"
        } catch { notice = "Health unavailable. Confirm this service has a Docker health check and refresh." }
    }

    @MainActor private func restore(_ app: ApplicationRelease, _ target: ApplicationRelease) async {
        guard authorized, !busy, current == app, previous == target.id, phrase == app.confirmation else { return }
        let confirmation = phrase
        busy = true; previous = ""; phrase = ""
        notice = "Checking the current release and restoring the selected image…"
        defer { busy = false }
        do {
            let client = try DesktopAIWorkspaceClient(settings: desktop.settings)
            let id = try await client.rollback(current: app, target: target, confirmation: confirmation)
            let fresh = try await client.applicationReleases()
            inventory = fresh
            guard let running = fresh.confirmed(id, replacing: app, with: target) else {
                throw DesktopAIWorkspaceClient.ClientError.invalidResponse
            }
            chosen = running.id
            notice = "Rollback verified. The selected image passed its launch health check."
        } catch {
            inventory = nil
            notice = "Rollback could not be confirmed. Refresh and check the running release before trying again."
        }
    }
}
