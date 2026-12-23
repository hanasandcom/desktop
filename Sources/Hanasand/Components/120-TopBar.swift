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

struct TopBar: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    @Environment(\.locale) private var locale
    @State var confirmLogout = false
    @State var showOptions = false

    var body: some View {
        HStack(spacing: 12) {
            let title = model.selectedSection == .dashboard && model.selectedDashboardPath != nil
                ? model.selectedDashboardTitle : model.selectedSection.title
            Text(model.selectedSection == .command ? model.selectedProject : locale.desktopText(title))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.text)
            Spacer()
            if !model.status.ok {
                AgentStatusPill(status: model.status)
            }
            if model.updateStatus.shouldShowUpdateAvailable {
                UpdateStatusPill()
            }
            if model.selectedSection != .command {
                TopBarIconButton(
                    icon: model.aiRightRailMode == .hidden ? "sidebar.right" : "eye.slash",
                    label: model.aiRightRailMode == .hidden ? "Tools" : "Hide",
                    active: model.aiRightRailMode != .hidden
                ) {
                    model.toggleAIRightRailFromHeader()
                }
            }
            if model.hasHanasandAuth && !(model.selectedSection == .mail && model.mailReaderVisible) {
                Menu {
                    Button {
                        model.usePersonalWorkspace()
                    } label: {
                        if model.selectedOrganizationID.isEmpty {
                            Label("Personal", systemImage: "checkmark")
                        } else {
                            Text("Personal")
                        }
                    }
                    if !model.organizationDirectory.isEmpty { Divider() }
                    ForEach(model.organizationDirectory.filter { organization in
                        organization.status == "active"
                            && model.organizationMemberships.contains { $0.id == organization.id && $0.status == "active" }
                    }) { organization in
                        Button {
                            Task { await model.selectOrganization(organization) }
                        } label: {
                            if model.selectedOrganizationID == organization.id {
                                Label(organization.name, systemImage: "checkmark")
                            } else {
                                Text(organization.name)
                            }
                        }
                        .disabled(model.selectedOrganizationID == organization.id || model.isLoadingOrganizationDirectory)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(model.selectedOrganizationID.isEmpty ? locale.desktopText("Personal") : model.selectedWorkspaceName)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, 8)
                    .frame(height: 30)
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .help("Switch workspace")
                .accessibilityLabel("Workspace: \(model.selectedWorkspaceName)")
            }
            Button {
                showOptions.toggle()
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(theme.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showOptions, arrowEdge: .top) {
                VStack(spacing: 6) {
                    Button {
                        showOptions = false
                        model.recordCommand("open_section_settings")
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 7) {
                        Text(DesktopCopy.text("language", language: model.selectedLanguage))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.textTertiary)
                        HStack(spacing: 7) {
                            ForEach([DesktopLanguage.norwegian, .english, .spanish]) { language in
                                DesktopLanguageButton(language: language, isSelected: model.selectedLanguage == language, compact: true) {
                                    model.selectLanguage(language)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Rectangle()
                        .fill(theme.divider)
                        .frame(height: 1)

                    Button(role: .destructive) {
                        showOptions = false
                        confirmLogout = true
                    } label: {
                        Label("Log out", systemImage: "rectangle.portrait.and.arrow.right")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .font(.system(size: 13, weight: .medium))
                .padding(8)
                .frame(width: 210)
                .background(theme.cardRaised)
            }
            .help("More options")
            .accessibilityLabel("More options")
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(theme.textSecondary)
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background(theme.commandBar)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.divider)
                .frame(height: 1)
        }
        .confirmationDialog("Log out of Hanasand?", isPresented: $confirmLogout) {
            Button("Log out", role: .destructive) {
                Task { await model.logoutFromHanasand() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears the desktop app session and returns to the login screen.")
        }
        .task(id: model.userIDForRequests) {
            guard model.hasHanasandAuth else { return }
            await model.loadOrganizationDirectory()
        }
    }
}
