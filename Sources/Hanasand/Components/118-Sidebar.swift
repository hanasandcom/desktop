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

struct Sidebar: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if model.sidebarVisible {
                    HanasandLogo()
                        .frame(width: 28, height: 28)
                    Text("Hanasand")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.text)
                    Spacer()
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.9)) {
                            model.sidebarVisible = false
                        }
                    } label: {
                        Image(systemName: "sidebar.left")
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(theme.textSecondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Collapse Sidebar")
                    .accessibilityLabel("Collapse Sidebar")
                } else {
                    HanasandLogo()
                        .frame(width: 28, height: 28)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, model.sidebarVisible ? 18 : 20)
            .padding(.top, 16)
            .padding(.bottom, 20)

            if !model.sidebarVisible {
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.9)) {
                        model.sidebarVisible = true
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(theme.textSecondary)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 8)
                .help("Expand Sidebar")
                .accessibilityLabel("Expand Sidebar")
            }

            ScrollView {
                VStack(alignment: model.sidebarVisible ? .leading : .center, spacing: 4) {
                    ForEach([DesktopSection.command, .control, .dashboard, .browser, .ide, .mail, .documents, .images, .server, .updates], id: \.id) { section in
                        Button {
                            model.selectedSection = section
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: section.icon)
                                    .font(.system(size: 15, weight: model.selectedSection == section ? .semibold : .regular))
                                    .foregroundStyle(model.selectedSection == section ? theme.accent : theme.textSecondary)
                                    .frame(width: 18, height: 18)
                                if model.sidebarVisible {
                                    Text(section.title)
                                        .font(.system(size: 13, weight: model.selectedSection == section ? .semibold : .regular))
                                        .foregroundStyle(model.selectedSection == section ? theme.text : theme.textSecondary)
                                        .lineLimit(1)
                                }
                                if !model.sidebarVisible { Spacer(minLength: 0) }
                            }
                            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                            .padding(.horizontal, 10)
                            .background(model.selectedSection == section ? theme.sidebarSelected : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(model.sidebarVisible ? "" : section.title)
                        .accessibilityLabel(section.title)
                    }
                    .padding(.horizontal, 8)

                    if model.sidebarVisible {
                    HStack {
                        Text("Projects")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.textTertiary)
                        Spacer()
                        Button {
                            model.createProject()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.textSecondary)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Create project")
                        .accessibilityLabel("Create project")
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 22)
                    .padding(.bottom, 6)

                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(model.realProjects) { project in
                            ProjectRow(project: project, isSelected: model.selectedSection == .command && model.selectedProject == project.title) {
                                model.selectedSection = .command
                                model.selectedProject = project.title
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    }
                }
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, 8)

            if model.sidebarVisible {
            Rectangle()
                .fill(theme.divider)
                .frame(height: 1)
                .padding(.horizontal, 16)

            NavRow(icon: DesktopSection.settings.icon, title: DesktopSection.settings.title, isSelected: model.selectedSection == .settings) {
                model.selectedSection = .settings
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            } else {
                Button { model.selectedSection = .settings } label: {
                    Image(systemName: DesktopSection.settings.icon)
                        .font(.system(size: 15))
                        .foregroundStyle(model.selectedSection == .settings ? theme.accent : theme.textSecondary)
                        .frame(width: 38, height: 38)
                        .frame(maxWidth: .infinity)
                        .background(model.selectedSection == .settings ? theme.sidebarSelected : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(DesktopSection.settings.title)
            }
        }
        .background(theme.sidebar)
    }
}
