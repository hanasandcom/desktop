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

struct AppUpdateCard: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    @State private var refreshRotation = 0.0

    private var isUpToDate: Bool {
        model.updateStatus.isUpToDate
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: isUpToDate ? "checkmark.seal.fill" : "arrow.triangle.2.circlepath")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(isUpToDate ? theme.green : theme.accent)
                    .frame(width: 38, height: 38)
                    .background(isUpToDate ? theme.green.opacity(0.15) : theme.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 7) {
                    Text(model.updateStatus.localizedTitle(language: model.selectedLanguage))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.text)
                    Text(model.updateStatus.localizedMessage(language: model.selectedLanguage))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(2)
                }
                Spacer()
                if model.updateStatus.isBusy {
                    ProgressView()
                        .scaleEffect(0.70)
                        .frame(width: 34, height: 34)
                        .accessibilityLabel("Checking for updates")
                } else {
                    Button {
                        Task {
                            await model.checkForUpdates()
                        }
                        withAnimation(.easeInOut(duration: 0.55)) {
                            refreshRotation += 360
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.accent)
                            .frame(width: 34, height: 34)
                            .background(theme.cardRaised)
                            .clipShape(Circle())
                            .rotationEffect(.degrees(refreshRotation))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Check for updates")
                    .help("Check for updates")
                }
            }

            if let manifest = model.updateManifest {
                Text(DesktopCopy.releaseNotes(
                    version: manifest.latestVersion,
                    original: model.updateHistory.first(where: { $0.version == manifest.latestVersion })?.notes ?? manifest.notes,
                    language: model.selectedLanguage
                ))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.textTertiary)
            }
        }
        .padding(18)
        .background(theme.card)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(theme.divider, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
