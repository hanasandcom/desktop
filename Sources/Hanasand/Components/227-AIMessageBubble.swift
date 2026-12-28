import AppKit
import ApplicationServices
import Combine
import CryptoKit
import Darwin
import Foundation
import Network
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct AIMessageBubble: View {
    @Environment(\.desktopTheme) var theme
    @EnvironmentObject var model: DesktopAgentModel
    let message: AIChatMessage
    @State var isHovered = false
    @State var didCopy = false

    var body: some View {
        if message.isReconnectNotice {
            AIReconnectNoticeView(message: message)
        } else {
            standardMessage
        }
    }

    private var team: AgentTeam { AgentTeam(message) }

    private var showsMessageText: Bool {
        let text = team.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        guard message.role == .assistant else { return true }
        if message.artifacts.contains(where: { $0.kind == "visualization" && $0.title == text }) { return false }
        return !(text.contains("\"visualization\"") && (text.hasPrefix("{") || text.hasPrefix("<tool_call>") || text.hasPrefix("```json")))
    }

    var standardMessage: some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 6) {
            HStack {
                if message.role == .user {
                    Spacer(minLength: 0)
                }
                VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 8) {
                    if message.role == .assistant && message.isPending {
                        AIWorkingProgressView(message: message)
                    } else if showsMessageText {
                        AIMessageContentView(content: team.content, isError: message.isError,
                                             rendersMarkdown: message.role == .assistant)
                            .padding(message.role == .user ? 14 : 0)
                            .background {
                                if message.role == .user {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(theme.cardRaised)
                                        .strokeBorder(theme.divider, lineWidth: 1)
                                }
                            }
                    }
                    if message.role == .assistant && !team.workers.isEmpty {
                        AgentProfiles(team: team)
                    }
                    if message.role == .user && !message.attachments.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 7) {
                                ForEach(Array(message.attachments.prefix(25).enumerated()), id: \.offset) { index, attachment in
                                    AIChatAttachmentPreview(attachment: attachment, livePreview: model.aiImagePreviews[message.id]?[index])
                                        .id(attachment.id)
                                }
                            }
                        }
                        .defaultScrollAnchor(.trailing)
                        .frame(height: 108)
                    }

                    if message.role == .assistant,
                       let liveBrowsers = model.aiBrowserPreviews[message.id], !liveBrowsers.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 8) {
                                ForEach(liveBrowsers, id: \.browser.id) { liveBrowser in
                                    AILiveBrowserPreviewCard(
                                        preview: liveBrowser,
                                        activityTitle: message.toolProgressLabel ?? DesktopCopy.text("browserWorking", language: model.selectedLanguage)
                                    )
                                }
                            }
                        }
                    }

                    if message.role == .assistant {
                        let referencedFiles = AIFileReferenceParser.references(in: message.content, changedFiles: model.changedFileSummary)
                        if !referencedFiles.isEmpty {
                            AIChangedFilesInlinePanel(files: Array(referencedFiles.prefix(6)))
                        }
                        let targets = uniqueToolTargets
                        if !message.isPending && !targets.isEmpty {
                            ScrollViewReader { proxy in
                                ScrollView(.vertical) {
                                    LazyVStack(alignment: .leading, spacing: 8) {
                                        ForEach(targets) { target in
                                            AIResultTargetCard(target: target)
                                                .id(target.id)
                                        }
                                    }
                                }
                                .scrollIndicators(.visible)
                                .frame(height: CGFloat(min(targets.count, 5)) * 58)
                                .onAppear {
                                    guard model.visualFixtureScrolledAIResults,
                                          let target = targets.dropFirst(5).first else { return }
                                    DispatchQueue.main.async {
                                        proxy.scrollTo(target.id, anchor: .top)
                                    }
                                }
                            }
                            .padding(.top, 4)
                            .accessibilityLabel("Virtual machine results")
                        }
                        if !message.artifacts.isEmpty {
                            VStack(alignment: .leading, spacing: 7) {
                                ForEach(Array(message.artifacts.enumerated()), id: \.offset) { item in
                                    if item.element.kind == "visualization" {
                                        if let card = try? AIVisualization(item.element) {
                                            AIVisualizationCard(card: card)
                                        }
                                    } else {
                                        AIArtifactCard(artifact: item.element)
                                    }
                                }
                            }
                            .padding(.top, 4)
                        }
                    }
                }
                .frame(maxWidth: message.role == .user ? 720 : 900, alignment: message.role == .user ? .trailing : .leading)
                if message.role == .assistant {
                    Spacer(minLength: 0)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if isHovered && showsMessageText {
                copyButton
                    .padding(.top, message.role == .user ? 6 : 0)
                    .padding(.trailing, message.role == .user ? 12 : 0)
                    .transition(.opacity)
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }

    var copyButton: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(message.content, forType: .string)
            didCopy = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                didCopy = false
            }
        } label: {
            Label(didCopy ? "Copied" : "Copy", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.textTertiary)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(theme.card.opacity(0.62))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var uniqueToolTargets: [AIToolActivityTarget] {
        var targets: [String: AIToolActivityTarget] = [:]
        for target in message.toolActivities.flatMap(\.targets) {
            targets[target.id] = target
        }
        return targets.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

private struct AIArtifactCard: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    let artifact: AIArtifact

    private var isNavigation: Bool { artifact.kind == "app_navigation" || artifact.kind == "host_power_preview" }

    var body: some View {
        Group {
            if artifact.kind == "mail_search_results", let results = array(artifact.data?["results"]) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(artifact.displayTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                    ForEach(Array(results.prefix(12).enumerated()), id: \.offset) { item in
                        if let values = object(item.element) {
                            Button {
                                model.openAIArtifact(artifact, result: item.element)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    (string(values["subject"]).map { Text(verbatim: $0) } ?? Text("(No subject)"))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(theme.text)
                                        .lineLimit(1)
                                    Text(sender(values["from"]))
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(theme.textSecondary)
                                        .lineLimit(1)
                                    Text(string(values["preview"]) ?? "")
                                        .font(.system(size: 11))
                                        .foregroundStyle(theme.textTertiary)
                                        .lineLimit(2)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(9)
                                .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if bool(artifact.data?["searchTruncated"]) == true {
                        Text("Search was limited. Try a specific mailbox for more results.")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(theme.textTertiary)
                    }
                }
            } else if artifact.kind == "mail_message" {
                VStack(alignment: .leading, spacing: 7) {
                    Text(sender(artifact.data?["from"]))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                    Text(string(artifact.data?["text"]) ?? "")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.text)
                        .textSelection(.enabled)
                        .lineLimit(12)
                    if let attachments = array(artifact.data?["attachments"]), !attachments.isEmpty {
                        HStack(spacing: 5) {
                            ForEach(Array(attachments.prefix(8).enumerated()), id: \.offset) { item in
                                if let values = object(item.element), let name = string(values["name"]) {
                                    Label(name, systemImage: "paperclip")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(theme.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    Button { model.openAIArtifact(artifact) } label: {
                        Label("Open in Mail", systemImage: "envelope.open")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .frame(maxWidth: 600, alignment: .leading)
                .background(theme.card.opacity(0.72), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(theme.divider, lineWidth: 1))
            } else if artifact.kind == "host_power_preview" {
                AIHostPowerPreviewCard(artifact: artifact)
            } else {
                Button { model.openAIArtifact(artifact) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: symbol)
                            .foregroundStyle(theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(artifact.displayTitle)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.text)
                                .lineLimit(1)
                            Text(detail)
                                .font(.system(size: 11))
                                .foregroundStyle(theme.textSecondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.textTertiary)
                    }
                    .padding(10)
                    .frame(maxWidth: 540, alignment: .leading)
                    .background(theme.card.opacity(0.72), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(theme.divider, lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!isNavigation && artifact.kind != "mail_message")
            }
        }
    }

    private var symbol: String {
        switch artifact.kind ?? "" {
        case "app_navigation": "arrowshape.turn.up.right"
        case "host_power_preview": "server.rack"
        case "mail_message": "envelope.open"
        default: "doc.text"
        }
    }

    private var detail: String {
        if artifact.kind == "mail_message" {
            return String((string(artifact.data?["text"]) ?? "Open this message in Mail.").prefix(180))
        }
        if artifact.kind == "host_power_preview" {
            let action = string(artifact.data?["action"]) == "reboot" ? "Restart" : "Shut down"
            let running = integer(artifact.data?["runningVmCount"]) ?? 0
            let unknown = integer(artifact.data?["unverifiedVmCount"]) ?? 0
            let impact = unknown > 0 ? " · \(unknown) VM status unknown" : ""
            return "\(action) host · \(running) running VMs affected\(impact). Review in Infrastructure."
        }
        return artifact.displayDetail
    }

    private func string(_ value: DesktopAIJSONValue?) -> String? {
        guard case .string(let result)? = value else { return nil }
        return result
    }

    private func bool(_ value: DesktopAIJSONValue?) -> Bool? {
        guard case .bool(let result)? = value else { return nil }
        return result
    }

    private func integer(_ value: DesktopAIJSONValue?) -> Int? {
        guard case .number(let result)? = value, result.isFinite else { return nil }
        return Int(result)
    }

    private func array(_ value: DesktopAIJSONValue?) -> [DesktopAIJSONValue]? {
        guard case .array(let result)? = value else { return nil }
        return result
    }

    private func object(_ value: DesktopAIJSONValue) -> [String: DesktopAIJSONValue]? {
        guard case .object(let result) = value else { return nil }
        return result
    }

    private func sender(_ value: DesktopAIJSONValue?) -> String {
        guard let entries = array(value), let first = entries.first,
              let address = object(first) else { return "" }
        return string(address["name"]) ?? string(address["email"]) ?? ""
    }
}

private struct AIHostPowerPreviewCard: View {
    @Environment(\.locale) private var locale
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    let artifact: AIArtifact
    @State private var isSending = false
    @State private var status = ""

    private var hostID: String { string(artifact.data?["host"]?.flatObject?["id"]) ?? "" }
    private var hostName: String { string(artifact.data?["host"]?.flatObject?["displayName"]) ?? hostID.capitalized }
    private var action: String { string(artifact.data?["action"]) ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "server.rack")
                    .foregroundStyle(theme.accent)
                Text("\(locale.desktopText(action == "reboot" ? "Restart" : "Shut down")) \(hostName)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.text)
            }
            detail
                .font(.system(size: 11))
                .foregroundStyle(theme.textSecondary)
            HStack {
                if !status.isEmpty {
                    Text(locale.desktopText(status))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                }
                Spacer()
                Button {
                    guard !isSending else { return }
                    isSending = true
                    status = "Checking current workload…"
                    Task { @MainActor in
                        defer { isSending = false }
                        do {
                            status = try await model.requestAIHostPower(hostID: hostID, displayName: hostName, action: action)
                        } catch {
                            status = error.localizedDescription
                        }
                    }
                } label: {
                    Label(isSending ? "Working…" : (action == "reboot" ? "Restart host" : "Shut down host"), systemImage: action == "reboot" ? "arrow.clockwise" : "power")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(action == "poweroff" ? theme.danger : theme.accent)
                }
                .buttonStyle(.plain)
                .disabled(isSending || !["inspur", "ovh"].contains(hostID) || !["poweroff", "reboot"].contains(action))
            }
        }
        .padding(10)
        .frame(maxWidth: 540, alignment: .leading)
        .background(theme.card.opacity(0.72), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(theme.divider, lineWidth: 1))
    }

    private var detail: Text {
        let vmCount = integer(artifact.data?["runningVmCount"]) ?? 0
        let serviceCount = integer(artifact.data?["runningServiceCount"]) ?? 0
        let unknown = integer(artifact.data?["unverifiedVmCount"]) ?? 0
        let summary = Text("\(serviceCount) running services and \(vmCount) running VMs reported. Current impact will be checked before any action.")
        guard unknown > 0 else { return summary }
        let warning = Text("\(unknown) VM statuses could not be verified.")
        return Text("\(summary) \(warning)")
    }

    private func string(_ value: DesktopAIJSONValue?) -> String? {
        guard case .string(let result)? = value else { return nil }
        return result
    }

    private func integer(_ value: DesktopAIJSONValue?) -> Int? {
        guard case .number(let result)? = value, result.isFinite else { return nil }
        return Int(result)
    }
}

private extension DesktopAIJSONValue {
    var flatObject: [String: DesktopAIJSONValue]? {
        guard case .object(let object) = self else { return nil }
        return object
    }
}

private struct AIChatAttachmentPreview: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    let attachment: AIChatAttachment
    let livePreview: String?
    @State private var image: NSImage?
    @State private var shimmer = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                } else if attachment.isPending {
                    ZStack {
                        theme.cardRaised
                        Image(systemName: "photo")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(theme.textTertiary)
                        LinearGradient(
                            colors: [.clear, theme.text.opacity(0.13), .clear],
                            startPoint: shimmer ? .topLeading : .bottomTrailing,
                            endPoint: shimmer ? .bottomTrailing : .topLeading
                        )
                    }
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(theme.textTertiary)
                }
            }
            .frame(width: 104, height: 78)
            .clipped()
            Text(attachment.name)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .frame(width: 104, alignment: .leading)
        }
        .padding(5)
        .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(theme.divider, lineWidth: 1))
        .task(id: attachment.id + (livePreview ?? "")) {
            if let livePreview, let encoded = livePreview.split(separator: ",", maxSplits: 1).last,
               let data = Data(base64Encoded: String(encoded)), let liveImage = NSImage(data: data) {
                image = liveImage
            }
            if let localURL = attachment.localURL {
                let access = localURL.startAccessingSecurityScopedResource()
                defer { if access { localURL.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: localURL), let local = NSImage(data: data) {
                    image = local
                }
            }
            if !attachment.isPending { await loadThumbnail() }
        }
        .task(id: attachment.isPending) {
            guard attachment.isPending else { return }
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.8)) { shimmer.toggle() }
                try? await Task.sleep(nanoseconds: 800_000_000)
            }
        }
    }

    @MainActor private func loadThumbnail() async {
        let settings = model.settings
        let canUseAccount = settings.impersonatingUserID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && settings.impersonationToken.isEmpty
        guard canUseAccount, !settings.userID.isEmpty, !settings.authToken.isEmpty,
              let client = try? NativeCDNFilePreviewClient(
                baseURL: settings.cdnBaseURL.normalizedBaseURL,
                userID: settings.userID, token: settings.authToken
              ) else { return }
        for thumbnail in [true, false] {
            guard !Task.isCancelled else { return }
            guard let preview = try? await client.load(id: attachment.id, thumbnail: thumbnail),
                  !Task.isCancelled, preview.isImage, let decoded = NSImage(data: preview.data) else { continue }
            image = decoded
            return
        }
    }
}

private struct AIResultTargetCard: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    let target: AIToolActivityTarget
    @State private var pendingPowerAction: String?

    private var isRunning: Bool {
        ["running", "online", "starting"].contains(target.state?.lowercased() ?? "")
    }

    private var powerActions: [String] {
        isRunning ? ["Stop", "Restart"] : ["Start"]
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(isRunning ? theme.green : theme.danger)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(target.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                Text([target.type.uppercased(), target.state].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                if target.type == "vm" {
                    model.openNativeDashboard(path: "/vms", label: "VMs", detailID: target.name)
                } else {
                    model.selectedSection = .server
                }
            } label: {
                Image(systemName: target.type == "vm" ? "terminal" : "server.rack")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
                    .overlay(Circle().stroke(theme.divider, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("Open \(target.name)")
            .accessibilityLabel("Open \(target.name)")
            if target.type == "vm", target.canManage == true {
                Menu {
                    ForEach(powerActions, id: \.self) { action in
                        Button(action) { pendingPowerAction = action }
                    }
                } label: {
                    Image(systemName: isRunning ? "stop" : "play")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(isRunning ? theme.textSecondary : theme.green)
                        .frame(width: 34, height: 34)
                        .contentShape(Circle())
                        .overlay(Circle().stroke(theme.divider, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .disabled(model.isVisualFixture)
                .help("Power options for \(target.name)")
                .accessibilityLabel("Power options for \(target.name)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: 520, alignment: .leading)
        .background(theme.card.opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(theme.divider.opacity(0.72), lineWidth: 1))
        .confirmationDialog("Confirm VM action", isPresented: Binding(
            get: { pendingPowerAction != nil },
            set: { if !$0 { pendingPowerAction = nil } }
        ), titleVisibility: .visible, presenting: pendingPowerAction) { action in
            Button("\(action) \(target.name)", role: action == "Stop" ? .destructive : nil) {
                let vm = DashboardVM(
                    name: target.name,
                    owner: nil,
                    createdBy: nil,
                    accessUsers: nil,
                    status: target.state,
                    type: nil,
                    architecture: nil,
                    created: nil,
                    lastUsed: nil,
                    description: nil,
                    imageOS: nil,
                    imageVersion: nil,
                    cpuLimit: nil,
                    memoryLimit: nil,
                    ipv4: nil,
                    lastChecked: nil
                )
                Task { await model.runVirtualMachineAction(vm, action: action.lowercased()) }
            }
            Button("Cancel", role: .cancel) { pendingPowerAction = nil }
        } message: { _ in
            Text("The VM power state may change. Confirm this action for \(target.name).")
        }
    }
}

struct AIWorkingProgressView: View {
    @Environment(\.locale) private var locale
    @Environment(\.desktopTheme) var theme
    let message: AIChatMessage

    var body: some View {
        TimelineView(.periodic(from: message.createdAt, by: 1)) { timeline in
            HStack(spacing: 8) {
                AIProgressShimmer(text: message.toolProgressLabel ?? locale.desktopText(message.content.isEmpty ? "Thinking" : "Working"))
                Spacer(minLength: 8)
                Text(verbatim: Self.elapsedText(since: message.createdAt, at: timeline.date))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .fixedSize()
                    .foregroundStyle(theme.textTertiary)
            }
            .frame(maxWidth: 900, alignment: .leading)
        }
    }

    static func elapsedText(since start: Date, at date: Date) -> String {
        let seconds = max(1, Int(date.timeIntervalSince(start).rounded()))
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds / 3600)h \(seconds / 60 % 60)m \(seconds % 60)s"
    }
}

private struct AIProgressShimmer: View {
    @Environment(\.desktopTheme) var theme
    @State private var sweep = false
    let text: String

    var body: some View {
        let label = HStack(spacing: 7) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
            Text(text)
                .font(.system(size: 13, weight: .semibold))
        }
        label
            .foregroundStyle(theme.textTertiary)
            .overlay {
                GeometryReader { geometry in
                    LinearGradient(
                        colors: [.clear, theme.text.opacity(0.76), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: max(40, geometry.size.width * 0.42))
                    .offset(x: sweep ? geometry.size.width : -geometry.size.width * 0.42)
                }
                .mask(label)
                .allowsHitTesting(false)
            }
            .onAppear {
                withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
                    sweep = true
                }
            }
    }
}

struct AIWorkingStepRow: View {
    @Environment(\.desktopTheme) var theme
    let event: AITraceEvent?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(summary)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(summaryColor)
                .lineLimit(3)
                .textSelection(.enabled)

            if let command {
                Text(command)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.text)
                    .lineLimit(3)
                    .textSelection(.enabled)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(theme.cardRaised.opacity(0.82))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            if let detail {
                Text(detail)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(theme.textTertiary)
                    .lineLimit(4)
                    .textSelection(.enabled)
            }
        }
    }

    var summary: String {
        guard let event else {
            return "Preparing the run and waiting for the first model event."
        }
        switch event.kind {
        case .system:
            return event.title
        case .thought:
            return event.title
        case .tool:
            if let fileSummary {
                if event.detail.statusToken == "completed" {
                    return "Finished \(fileSummary)"
                }
                return "Editing \(fileSummary)"
            }
            if event.detail.lowercased().contains("error") {
                return "Retrying \(event.humanReadableTarget) with a safer path"
            }
            if event.detail.statusToken == "completed" {
                return "Finished \(event.humanReadableTarget)"
            }
            if event.detail.statusToken == "running" || event.detail.isEmpty {
                return "Working on \(event.humanReadableTarget)"
            }
            return event.humanReadableTarget
        case .file:
            return "File result: \(event.title)"
        case .error:
            return "Error: \(event.title)"
        }
    }

    var command: String? {
        guard let event else { return nil }
        if event.detail.statusToken == "error" || event.detail.lowercased().contains("error") {
            return nil
        }
        if event.title.hasPrefix("Ran command ") {
            return String(event.title.dropFirst("Ran command ".count))
        }
        if event.title.hasPrefix("Started process ") {
            return String(event.title.dropFirst("Started process ".count))
        }
        if let command = event.detail.value(after: "Command:") {
            return command
        }
        let lines = event.detail
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("Command:") {
                return String(trimmed.dropFirst("Command:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if trimmed.hasPrefix("$ ") {
                return String(trimmed.dropFirst(2))
            }
        }
        return nil
    }

    var fileSummary: String? {
        guard let event else { return nil }
        if let writing = event.detail.value(after: "Writing ") {
            return writing
        }
        if let reading = event.detail.value(after: "Reading ") {
            return reading
        }
        if let patching = event.detail.value(after: "Patching ") {
            return patching
        }
        if let creating = event.detail.value(after: "Creating files in ") {
            return creating
        }
        if let wrote = event.detail.value(after: "Wrote ") {
            return wrote
        }
        return nil
    }

    var detail: String? {
        guard let event else { return nil }
        let clean = event.detail.cleanedTraceDetail
        guard !clean.isEmpty else { return nil }
        let lowered = clean.lowercased()
        if lowered == "running" || lowered == "completed" || event.detail.statusToken == "error" || lowered.contains("enoent") || lowered.contains("posix_spawn") {
            return nil
        }
        if clean.hasPrefix("Command:") || clean.hasPrefix("$ ") || clean.hasPrefix("Reading ") || clean.hasPrefix("Writing ") || clean.hasPrefix("Patching ") || clean.hasPrefix("Wrote ") {
            return nil
        }
        return clean
    }

    var summaryColor: Color {
        guard let event else { return theme.textTertiary }
        return event.kind == .error || event.detail.statusToken == "error" ? theme.danger : theme.textTertiary
    }
}

extension String {
    var lowercasedFirst: String {
        guard let first else { return self }
        return String(first).lowercased() + String(dropFirst())
    }

    var cleanedTraceDetail: String {
        var clean = trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = ["running · ", "completed · ", "error · "]
        for prefix in prefixes where clean.lowercased().hasPrefix(prefix) {
            clean = String(clean.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return clean
    }

    var statusToken: String? {
        let clean = trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if clean == "running" || clean.hasPrefix("running ·") { return "running" }
        if clean == "completed" || clean.hasPrefix("completed ·") { return "completed" }
        if clean == "error" || clean.hasPrefix("error ·") { return "error" }
        return nil
    }

    func value(after marker: String) -> String? {
        guard let range = range(of: marker) else { return nil }
        let after = self[range.upperBound...]
        let stops = ["\n", " · ", ". Command:", ". Exit code", ". Alive:"]
            .compactMap { after.range(of: $0)?.lowerBound }
        let stop = stops.min() ?? after.endIndex
        let value = after[..<stop].trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

extension AITraceEvent {
    var humanReadableTarget: String {
        let title = title
            .replacingOccurrences(of: "Scaffolded Next.js app ", with: "")
            .replacingOccurrences(of: "Generated marketing site in ", with: "")
            .replacingOccurrences(of: "Patched file ", with: "")
            .replacingOccurrences(of: "Updated file ", with: "")
            .replacingOccurrences(of: "Read file ", with: "")
        return title.isEmpty ? "this step" : title
    }
}
