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

struct SystemNativePanel: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    @State var searchText = ""
    @State var restartCandidate: DashboardDockerContainer?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SearchFieldRow(placeholder: "Search containers by name, status, or id", text: $searchText)
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.loadNativeDashboardData() } }
                    .labelStyle(.iconOnly)
                    .help("Refresh")
                    .disabled(model.isLoadingNativeDashboard)
            }
            if !model.dockerContainers.isEmpty {
                let running = model.dockerContainers.filter(\.isRunning).count
                HStack(spacing: 12) {
                    Text("Containers") + Text("  \(model.dockerContainers.count)")
                    Text("Running") + Text("  \(running)")
                    Text("Stopped") + Text("  \(model.dockerContainers.count - running)")
                }.font(.callout).foregroundStyle(theme.textSecondary)
            }
            if filteredContainers.isEmpty {
                if !model.isLoadingNativeDashboard {
                    Text(model.dockerContainers.isEmpty ? "No containers loaded" : "No matching containers")
                        .foregroundStyle(theme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                }
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(filteredContainers) { container in
                        Divider()
                        dockerContainerCard(container)
                    }
                }
            }
        }
        .confirmationDialog(
            "Restart Docker container?",
            isPresented: Binding(
                get: { restartCandidate != nil },
                set: { if !$0 { restartCandidate = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let container = restartCandidate {
                Button("Restart \(container.displayName)", role: .destructive) {
                    Task { await model.restartDockerContainer(container) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let container = restartCandidate {
                Text("This sends the same restart request as the website for \(container.displayName).")
            }
        }
    }

    var filteredContainers: [DashboardDockerContainer] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return model.dockerContainers }
        return model.dockerContainers.filter { container in
            [
                container.id,
                container.displayName,
                container.statusLabel,
                container.createdAt ?? "",
            ].joined(separator: " ").lowercased().contains(query)
        }
    }

    func dockerContainerCard(_ container: DashboardDockerContainer) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(container.displayName).font(.headline).lineLimit(1).truncationMode(.middle)
                Text(String(container.id.prefix(18))).textSelection(.enabled)
                if container.createdAt != nil { Text(container.createdLabel) }
            }
            Spacer()
            Label(container.statusLabel, systemImage: container.isRunning ? "checkmark.circle" : "pause.circle")
            VStack(alignment: .leading, spacing: 4) {
                Text("CPU  \(container.cpuLabel)")
                Text("RAM  \(container.memoryLabel)")
            }.monospacedDigit()
            if !container.isProtectedLogsContainer {
                Menu {
                    Button("Restart \(container.displayName)") { restartCandidate = container }
                } label: {
                    Label(container.displayName, systemImage: "ellipsis").labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(container.displayName)
            }
        }
        .font(.callout)
        .foregroundStyle(theme.text)
    }
}
