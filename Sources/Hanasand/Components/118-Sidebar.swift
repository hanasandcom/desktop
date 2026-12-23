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
    @Environment(\.locale) private var locale

    @State private var showsChats = true
    @State private var search = ""
    @State private var collapsed: Set<String> = []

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

            if model.selectedSection == .command {
                let layout = model.sidebarVisible ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 4))
                layout {
                    tab("Home", icon: "house", chats: false)
                    tab("Previous chats", icon: "sparkles", chats: true)
                }
                .padding(3)
                .background(theme.card, in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, model.sidebarVisible ? 16 : 8)
                .padding(.bottom, 10)
            }

            if model.selectedSection == .command && showsChats && model.sidebarVisible {
                ChatHistorySidebar()
            } else {
                navigation
            }
            Rectangle()
                .fill(theme.divider)
                .frame(height: 1)
                .padding(.horizontal, 16)
            SidebarAccount()
        }
        .background(theme.sidebar)
        .onChange(of: model.selectedSection, initial: true) { _, section in
            if section == .command {
                showsChats = true
                model.sidebarVisible = true
            }
        }
    }

    private func tab(_ title: String, icon: String, chats: Bool) -> some View {
        let selected = showsChats == chats && (!chats || model.sidebarVisible)
        return Button {
            showsChats = chats
            model.sidebarVisible = true
        } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? theme.text : theme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(selected ? theme.sidebarSelected : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(locale.desktopText(title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(locale.desktopText(title))
    }

    private func select(_ section: DesktopSection) {
        search = ""
        if section == .command {
            showsChats = true
            model.sidebarVisible = true
        }
        model.selectedSection = section
    }

    private var navigation: some View {
        let query = model.sidebarVisible ? search.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let groups = SidebarCatalog.groups(model, query: query, locale: locale)
        let sections = (SidebarCatalog.primary + SidebarCatalog.secondary).filter { section in
            query.isEmpty || section.title.localizedStandardContains(query)
                || locale.desktopText(section.title).localizedStandardContains(query)
        }
        return VStack(spacing: 6) {
            if model.sidebarVisible {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                    TextField("Search tools and pages", text: $search)
                        .textFieldStyle(.plain)
                        .onSubmit {
                            guard !query.isEmpty else { return }
                            if let first = sections.first { select(first) }
                            else { groups.first?.actions.first?.perform(with: model) }
                        }
                        .onExitCommand { search = "" }
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel("Clear search")
                    }
                }
                .foregroundStyle(theme.textSecondary)
                .padding(8)
                .background(theme.card, in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 16)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(sections) { section in
                        if section == .control && query.isEmpty { Divider().padding(.vertical, 4) }
                        row(section.title, icon: section.icon, selected: model.selectedSection == section) {
                            select(section)
                        }
                    }
                    ForEach(groups) { group in
                        let expanded = !model.sidebarVisible || !query.isEmpty || !collapsed.contains(group.id)
                        if model.sidebarVisible {
                            Button {
                                if expanded { collapsed.insert(group.id) } else { collapsed.remove(group.id) }
                            } label: {
                                HStack {
                                    Text(locale.desktopText(group.title))
                                    Spacer(minLength: 2)
                                    if query.isEmpty { Image(systemName: expanded ? "chevron.down" : "chevron.right") }
                                }
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.textTertiary)
                                .padding(.horizontal, 10).frame(minHeight: 26).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).disabled(!query.isEmpty).padding(.top, 8)
                        } else { Divider().padding(.vertical, 4) }
                        if expanded {
                            ForEach(group.actions, id: \.sidebarID) { action in
                                let selected = model.selectedSection == .dashboard && model.selectedDashboardPath == action.sidebarID
                                row(action.title, icon: action.icon, selected: selected) { action.perform(with: model) }
                            }
                        }
                    }
                    if groups.isEmpty && sections.isEmpty {
                        Text("No matching tools").foregroundStyle(theme.textSecondary).padding(8)
                    }
                }
                .padding(.horizontal, model.sidebarVisible ? 16 : 8)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func row(_ title: String, icon: String, selected: Bool, open: @escaping () -> Void) -> some View {
        let label = locale.desktopText(title)
        return Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? theme.accent : theme.textSecondary)
                    .frame(width: 18, height: 18)
                if model.sidebarVisible {
                    Text(verbatim: label)
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? theme.text : theme.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: model.sidebarVisible ? .leading : .center)
            .background(selected ? theme.sidebarSelected : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
