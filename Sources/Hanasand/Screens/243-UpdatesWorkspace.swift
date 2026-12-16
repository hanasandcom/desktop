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

struct UpdatesWorkspace: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme

    var body: some View {
        FeatureWorkspace(title: "Updates", subtitle: "", contentMaxWidth: .infinity, fillsAvailableHeight: true) {
            if !model.updateStatus.isUpToDate {
                HStack(spacing: 12) {
                    FeatureCard(title: "Installed", value: DesktopAgentModel.appVersion, icon: "shippingbox")
                    FeatureCard(title: "Latest", value: model.updateManifest?.latestVersion ?? "Checking", icon: "arrow.triangle.2.circlepath")
                }
            }

            AppUpdateCard()

            VersionHistoryPanel()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if model.updateManifest?.updateAvailable == true {
                NativeGroupPanel(title: updatePackageTitle, subtitle: updatePackageSubtitle) {
                    HStack(spacing: 10) {
                        Image(systemName: model.stagedUpdatePath == nil ? "tray" : "checkmark.seal.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(model.stagedUpdatePath == nil ? theme.textTertiary : theme.green)
                            .frame(width: 34, height: 34)
                            .background(theme.field)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Text(model.stagedUpdatePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "New versions are automatically installed in the background.")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(2)
                            .textSelection(.enabled)

                        Spacer(minLength: 0)

                        if model.stagedUpdatePath != nil {
                            ActionButton(title: "Reveal", icon: "folder") {
                                model.revealStagedUpdate()
                            }
                        }
                    }
                }
            }
        }
        .task {
            await model.checkForUpdates(automatic: true)
        }
    }

    var updatePackageTitle: String {
        model.backgroundInstalledUpdateVersion.isEmpty ? "Update package" : "Installed update"
    }

    var updatePackageSubtitle: String {
        if !model.backgroundInstalledUpdateVersion.isEmpty {
            return "Version \(model.backgroundInstalledUpdateVersion) is installed and will be used next time you restart the app."
        }
        return model.stagedUpdatePath == nil ? "" : "Ready in Application Support"
    }
}

private struct VersionHistoryPanel: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    @State private var visibleCount = 10

    private var visibleReleases: [AppUpdateRelease] {
        Array(model.updateHistory.prefix(visibleCount))
    }

    var body: some View {
        NativeGroupPanel(title: "Version history", subtitle: "Release notes") {
            if model.updateHistory.isEmpty {
                Text("Release notes will appear here as versions are published.")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.textTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(visibleReleases.enumerated()), id: \.element.id) { index, release in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: release.systemImage)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                                    .frame(width: 20, height: 20)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 8) {
                                        Text("Version \(release.version)")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(theme.text)
                                        Spacer(minLength: 8)
                                        if let date = release.formattedReleaseDate {
                                            Text(date)
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(theme.textTertiary)
                                        }
                                    }
                                    Text(release.notes)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(theme.textSecondary)
                                        .textSelection(.enabled)
                                }
                            }
                            .onAppear {
                                if index == visibleReleases.count - 1,
                                   visibleCount < model.updateHistory.count {
                                    visibleCount = min(visibleCount + 10, model.updateHistory.count)
                                }
                            }
                            if index < visibleReleases.count - 1 {
                                Rectangle()
                                    .fill(theme.divider)
                                    .frame(height: 1)
                            }
                        }
                    }
                    .padding(.trailing, 4)
                }
                .scrollIndicators(.automatic)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
