import SwiftUI

struct Sidebar: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    @Environment(\.locale) private var locale

    @State private var showsChats = true
    @State private var search = ""
    @State private var expandedGroups: Set<String> = []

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
            .padding(.bottom, 12)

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
#if DEBUG
        .onAppear {
            guard model.isVisualFixture else { return }
            if CommandLine.arguments.contains("--hanasand-review-route=sidebar-search-empty") {
                search = "zzyzx"
            } else if CommandLine.arguments.contains("--hanasand-review-route=sidebar-search-mail") {
                search = "mail"
            }
        }
#endif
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

    private func select(_ entry: SidebarCatalog.Entry) {
        search = ""
        switch entry {
        case .section(let section):
            if section == .command {
                showsChats = true
                model.sidebarVisible = true
            }
            model.selectedSection = section
        case .action(let action):
            action.perform(with: model)
        }
    }

    private func selected(_ entry: SidebarCatalog.Entry) -> Bool {
        entry.isSelected(section: model.selectedSection, path: model.selectedDashboardPath)
    }

    private var navigation: some View {
        let query = model.sidebarVisible ? search.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let groups = SidebarCatalog.groups(model, query: query, locale: locale)
        return VStack(spacing: 6) {
            if model.sidebarVisible {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                    TextField("Search tools and pages", text: $search)
                        .textFieldStyle(.plain)
                        .onSubmit {
                            guard !query.isEmpty else { return }
                            if let first = groups.first?.entries.first { select(first) }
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
                    ForEach(groups) { group in
                        if group.title.isEmpty {
                            entries(group.entries)
                        } else if model.sidebarVisible {
                            disclosure(group)
                        } else if let active = group.entries.first(where: selected) {
                            entries([active])
                        }
                    }
                    if !model.sidebarVisible { moreMenu(groups) }
                    if groups.isEmpty {
                        Text("No matching tools").foregroundStyle(theme.textSecondary).padding(8)
                    }
                }
                .padding(.horizontal, model.sidebarVisible ? 16 : 8)
                .padding(.bottom, 8)
            }
            .onChange(of: model.selectedSection, initial: true) { _, _ in revealSelection() }
            .onChange(of: model.selectedDashboardPath) { _, _ in revealSelection() }
        }
    }

    private func revealSelection() {
        let all = SidebarCatalog.groups(model, query: "", locale: locale)
        if let group = all.first(where: { !$0.title.isEmpty && $0.entries.contains(where: selected) }) {
            expandedGroups.insert(group.id)
        }
    }

    private func entries(_ items: [SidebarCatalog.Entry]) -> some View {
        ForEach(items) { entry in
            row(entry.title, icon: entry.icon, selected: selected(entry)) { select(entry) }
        }
    }

    @ViewBuilder private func disclosure(_ group: SidebarCatalog.Group) -> some View {
        let expanded = expandedGroups.contains(group.id)
        let active = group.entries.contains(where: selected)
        Button {
            if expanded { expandedGroups.remove(group.id) } else { expandedGroups.insert(group.id) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .medium))
                    .frame(width: 14)
                Text(verbatim: locale.desktopText(group.title))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(active && !expanded ? theme.accent : theme.textSecondary)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 25, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(locale.desktopText(expanded ? "Collapse" : "Expand"))
        .accessibilityLabel(locale.desktopText(group.title))
        .accessibilityValue(locale.desktopText(expanded ? "Collapse" : "Expand"))
        if expanded { entries(group.entries) }
    }

    private func moreMenu(_ groups: [SidebarCatalog.Group]) -> some View {
        Menu {
            ForEach(groups.filter { !$0.title.isEmpty }) { group in
                Menu(locale.desktopText(group.title)) {
                    ForEach(group.entries) { entry in
                        Button { select(entry) } label: {
                            Label(locale.desktopText(entry.title), systemImage: entry.icon)
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 30)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help(locale.desktopText("More"))
        .accessibilityLabel(locale.desktopText("More"))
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
            .frame(maxWidth: .infinity, minHeight: 30, alignment: model.sidebarVisible ? .leading : .center)
            .background(selected ? theme.sidebarSelected : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
