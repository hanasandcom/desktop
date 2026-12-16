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
        FeatureWorkspace(title: DesktopCopy.text("updates", language: model.selectedLanguage), subtitle: "", contentMaxWidth: .infinity, fillsAvailableHeight: true) {
            if !model.updateStatus.isUpToDate {
                HStack(spacing: 12) {
                    FeatureCard(title: DesktopCopy.text("installed", language: model.selectedLanguage), value: DesktopAgentModel.appVersion, icon: "shippingbox")
                    FeatureCard(title: DesktopCopy.text("latest", language: model.selectedLanguage), value: model.updateManifest?.latestVersion ?? DesktopCopy.text("checking", language: model.selectedLanguage), icon: "arrow.triangle.2.circlepath")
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

                        Text(model.stagedUpdatePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? DesktopCopy.text("backgroundInstall", language: model.selectedLanguage))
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
        DesktopCopy.text(model.backgroundInstalledUpdateVersion.isEmpty ? "updatePackage" : "installedUpdate", language: model.selectedLanguage)
    }

    var updatePackageSubtitle: String {
        if !model.backgroundInstalledUpdateVersion.isEmpty {
            return String(format: DesktopCopy.text("restartInstalled", language: model.selectedLanguage), model.backgroundInstalledUpdateVersion)
        }
        return model.stagedUpdatePath == nil ? "" : DesktopCopy.text("readyInSupport", language: model.selectedLanguage)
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
        NativeGroupPanel(title: DesktopCopy.text("versionHistory", language: model.selectedLanguage), subtitle: DesktopCopy.text("releaseNotes", language: model.selectedLanguage)) {
            if model.updateHistory.isEmpty {
                Text(DesktopCopy.text("emptyHistory", language: model.selectedLanguage))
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
                                        Text("\(DesktopCopy.text("version", language: model.selectedLanguage)) \(release.version)")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(theme.text)
                                        Spacer(minLength: 8)
                                        if let date = release.formattedReleaseDate(language: model.selectedLanguage) {
                                            Text(date)
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(theme.textTertiary)
                                        }
                                    }
                                    Text(DesktopCopy.releaseNotes(version: release.version, original: release.notes, language: model.selectedLanguage))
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
