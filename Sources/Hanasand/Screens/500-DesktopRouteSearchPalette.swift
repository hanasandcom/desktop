import AppKit
import Foundation
import SwiftUI

private struct DesktopRouteSearchItem: Identifiable {
    enum Destination {
        case section(DesktopSection)
        case dashboard(DesktopAction)
    }

    let id: String
    let title: String
    let detail: String
    let icon: String
    let destination: Destination

    @MainActor func open(using model: DesktopAgentModel) {
        switch destination {
        case .section(let section):
            model.selectedDashboardPath = nil
            model.selectedSection = section
        case .dashboard(let action):
            action.perform(with: model)
        }
    }
}

struct DesktopRouteSearchPalette: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    @Binding var isPresented: Bool
    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var searchFocused: Bool

    private var items: [DesktopRouteSearchItem] {
        let sections = [DesktopSection.command, .control, .dashboard, .browser, .ide, .mail, .documents, .images, .server, .updates, .settings]
        let sectionItems = sections.map { section in
            DesktopRouteSearchItem(
                id: "section:\(section.rawValue)",
                title: section.title,
                detail: "Open \(section.title)",
                icon: section.icon,
                destination: .section(section)
            )
        }
        let dashboardItems = (model.dashboardActions + model.adminActions).compactMap { action -> DesktopRouteSearchItem? in
            guard case .route(let path) = action.kind else { return nil }
            return DesktopRouteSearchItem(
                id: "route:\(path)",
                title: action.title,
                detail: "Page · \(path)",
                icon: action.icon,
                destination: .dashboard(action)
            )
        }
        var seen = Set<String>()
        return (sectionItems + dashboardItems).filter { item in
            let key = item.title.lowercased()
            return seen.insert(key).inserted
        }
    }

    private var results: [DesktopRouteSearchItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return items }
        return items.filter {
            "\($0.title) \($0.detail)".lowercased().contains(needle)
        }.sorted { lhs, rhs in
            relevance(lhs, query: needle) > relevance(rhs, query: needle)
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                    TextField("Search routes, cases, and threat actors", text: $query)
                        .font(.system(size: 20, weight: .regular))
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onSubmit(openSelected)
                        .onChange(of: query) { _, _ in selectedIndex = 0 }
                        .onKeyPress(.downArrow) { moveSelection(1) }
                        .onKeyPress(.upArrow) { moveSelection(-1) }
                        .onKeyPress(.escape) { close(); return .handled }
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(theme.textSecondary)
                            .frame(width: 40, height: 40)
                            .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close search")
                }
                .padding(.horizontal, 20)
                .frame(height: 76)

                Rectangle().fill(theme.divider).frame(height: 1)

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            Text("ROUTES")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(theme.textTertiary)
                                .padding(.horizontal, 12)
                                .padding(.top, 8)
                                .padding(.bottom, 4)

                            ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                                Button {
                                    item.open(using: model)
                                    close()
                                } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName: item.icon)
                                            .font(.system(size: 17, weight: .medium))
                                            .foregroundStyle(theme.text)
                                            .frame(width: 42, height: 42)
                                            .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 10))
                                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.divider, lineWidth: 1))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.title)
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundStyle(theme.text)
                                                .lineLimit(1)
                                            Text(item.detail)
                                                .font(.system(size: 13, weight: .regular))
                                                .foregroundStyle(theme.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(10)
                                    .contentShape(RoundedRectangle(cornerRadius: 10))
                                    .background(index == selectedIndex ? theme.cardRaised : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(index == selectedIndex ? theme.textTertiary : Color.clear, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .id(item.id)
                                .onHover { hovering in if hovering { selectedIndex = index } }
                            }

                            if results.isEmpty {
                                Text(query.isEmpty ? "Start typing to search everything" : "No results")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(theme.textSecondary)
                                    .frame(maxWidth: .infinity, minHeight: 150)
                            }
                        }
                        .padding(12)
                    }
                    .onChange(of: selectedIndex) { _, index in
                        guard results.indices.contains(index) else { return }
                        withAnimation(.easeInOut(duration: 0.12)) { proxy.scrollTo(results[index].id, anchor: .center) }
                    }
                }
            }
            .frame(maxWidth: 900, maxHeight: 680)
            .background(theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(theme.divider, lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 36, y: 18)
            .padding(28)
        }
        .onAppear { DispatchQueue.main.async { searchFocused = true } }
    }

    private func relevance(_ item: DesktopRouteSearchItem, query: String) -> Int {
        let title = item.title.lowercased()
        if title == query { return 3 }
        if title.hasPrefix(query) { return 2 }
        return 1
    }

    private func moveSelection(_ offset: Int) -> KeyPress.Result {
        guard !results.isEmpty else { return .handled }
        selectedIndex = (selectedIndex + offset + results.count) % results.count
        return .handled
    }

    private func openSelected() {
        guard results.indices.contains(selectedIndex) else { return }
        results[selectedIndex].open(using: model)
        close()
    }

    private func close() {
        isPresented = false
    }
}
