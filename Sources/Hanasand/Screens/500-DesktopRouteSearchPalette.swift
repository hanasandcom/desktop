import AppKit
import Foundation
import SwiftUI

private struct DesktopRouteSearchItem: Identifiable {
    enum Destination {
        case section(DesktopSection)
        case route(BrowserNativeRoute)
    }

    let id: String
    let title: String
    let detail: String
    let icon: String
    let destination: Destination
    let aliases: [String]
    let canonicalPath: String?

    @MainActor func open(using model: DesktopAgentModel) {
        switch destination {
        case .section(let section):
            model.selectedDashboardPath = nil
            model.selectedSection = section
        case .route(let route):
            _ = model.openNativeHanasandRoute(route)
        }
    }
}

struct DesktopRouteSearchPalette: View {
    @Environment(\.locale) private var locale
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    @Binding var isPresented: Bool
    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var searchFocused: Bool
    @FocusState private var chatFocused: Bool
    @State private var isAskingAI = false

    init(isPresented: Binding<Bool>, opensChat: Bool = false) {
        _isPresented = isPresented
        _isAskingAI = State(initialValue: opensChat)
    }

    private var items: [DesktopRouteSearchItem] {
        let sections = DesktopSection.allCases
        let sectionItems = sections.map { section in
            DesktopRouteSearchItem(
                id: "section:\(section.rawValue)",
                title: locale.desktopText(section.title),
                detail: "\(locale.desktopText("Open")) \(locale.desktopText(section.title))",
                icon: section.icon,
                destination: .section(section),
                aliases: DesktopRouteSearchMatcher.aliases(title: section.title, path: section.rawValue) + [section.title],
                canonicalPath: Self.path(for: section)
            )
        }
        let actions = (model.dashboardActions + model.adminActions).reduce(into: [String: DesktopAction]()) { result, action in
            if case .route(let path) = action.kind, result[path] == nil { result[path] = action }
        }
        let paths = Set(NativeDashboardDetail.routeRegistry + Array(actions.keys))
        let routeItems = paths.sorted().compactMap { path -> DesktopRouteSearchItem? in
            guard !Self.isUnsafeShortcutRoute(path),
                  NativeDashboardDetail.hasNativePanel(for: path) || actions[path] != nil else { return nil }
            let action = actions[path]
            let title = action?.title ?? Self.title(for: path)
            let icon = action?.icon ?? Self.icon(for: path)
            var components = URLComponents()
            components.scheme = "https"
            components.host = "hanasand.com"
            components.path = path
            guard let url = components.url else { return nil }
            let route = BrowserWorkspaceModel.nativeRoute(for: url.absoluteString)
                ?? BrowserNativeRoute(path: path, label: title, detailID: nil, caseContext: nil, section: nil, query: [:])
            return DesktopRouteSearchItem(
                id: "route:\(path)",
                title: locale.desktopText(title),
                detail: "\(locale.desktopText("Page")) · \(path)",
                icon: icon,
                destination: .route(route),
                aliases: DesktopRouteSearchMatcher.aliases(title: title, path: path) + [title],
                canonicalPath: route.path
            )
        }
        return sectionItems + routeItems
    }

    private var results: [DesktopRouteSearchItem] {
        let needle = DesktopRouteSearchMatcher.normalized(query)
        guard !needle.isEmpty else { return items }
        return DesktopRouteSearchMatcher.orderedResults(
            query: query,
            items: items,
            title: \.title,
            path: \.canonicalPath,
            aliases: \.aliases,
            searchableText: { "\($0.title) \($0.detail) \($0.aliases.joined(separator: " "))" },
            identifier: \.id,
            prefer: { lhs, rhs in
                if lhs.id.hasPrefix("route:"), !rhs.id.hasPrefix("route:") { return true }
                return lhs.id < rhs.id
            },
            score: { relevance($0, query: needle) }
        )
    }

    private var exactItems: [DesktopRouteSearchItem] {
        DesktopRouteSearchMatcher.exactMatches(
            query: query,
            items: items,
            title: \.title,
            path: \.canonicalPath,
            aliases: \.aliases,
            identifier: \.id,
            prefer: { lhs, rhs in
                if lhs.id.hasPrefix("route:"), !rhs.id.hasPrefix("route:") { return true }
                return lhs.id < rhs.id
            }
        )
    }

    private var asksAI: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var aiIsDefault: Bool { exactItems.count != 1 }
    private var selectableCount: Int { results.count + (asksAI ? 1 : 0) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 0) {
                if isAskingAI {
                    HStack {
                        Button {
                            isAskingAI = false
                            DispatchQueue.main.async { searchFocused = true }
                        } label: {
                            Label("Back to search", systemImage: "arrow.left")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.textSecondary)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    AIWorkspace(commandFocused: $chatFocused)
                        .environmentObject(model)
                        .environment(\.desktopTheme, theme)
                } else {
                HStack(spacing: 14) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                    TextField("Search or ask Hanasand AI…", text: $query)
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
                            if asksAI && aiIsDefault {
                                askAIButton(index: 0)
                            }

                            Text(locale.desktopText(query.isEmpty ? "QUICK ACCESS" : "ROUTES"))
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(theme.textTertiary)
                                .padding(.horizontal, 12)
                                .padding(.top, 8)
                                .padding(.bottom, 4)

                            ForEach(Array(results.enumerated()), id: \.element.id) { resultIndex, item in
                                let index = resultIndex + (asksAI && aiIsDefault ? 1 : 0)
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

                            if asksAI && !aiIsDefault {
                                askAIButton(index: results.count)
                            }

                            if results.isEmpty && !asksAI {
                                Text("Search routes or ask Hanasand AI")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(theme.textSecondary)
                                    .frame(maxWidth: .infinity, minHeight: 150)
                            } else if asksAI && results.isEmpty {
                                Text("No matching routes. Ask Hanasand AI instead.")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(theme.textSecondary)
                                    .frame(maxWidth: .infinity, minHeight: 56)
                            }
                        }
                        .padding(12)
                    }
                    .onChange(of: selectedIndex) { _, index in
                        guard index >= 0, index < selectableCount else { return }
                        if asksAI && aiIsDefault && index == 0 { return }
                        if asksAI && !aiIsDefault && index == results.count { return }
                        let resultIndex = index - (asksAI && aiIsDefault ? 1 : 0)
                        guard results.indices.contains(resultIndex) else { return }
                        withAnimation(.easeInOut(duration: 0.12)) { proxy.scrollTo(results[resultIndex].id, anchor: .center) }
                    }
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
        let title = DesktopRouteSearchMatcher.normalized(item.title)
        if title == query { return 4 }
        if item.aliases.contains(where: { DesktopRouteSearchMatcher.normalized($0) == DesktopRouteSearchMatcher.normalized(query) }) { return 3 }
        if title.hasPrefix(query) { return 2 }
        if item.aliases.contains(where: { DesktopRouteSearchMatcher.normalized($0).hasPrefix(query) }) { return 2 }
        return 1
    }

    private func moveSelection(_ offset: Int) -> KeyPress.Result {
        guard selectableCount > 0 else { return .handled }
        selectedIndex = (selectedIndex + offset + selectableCount) % selectableCount
        return .handled
    }

    private func openSelected() {
        if asksAI && aiIsDefault && selectedIndex == 0 {
            askAI()
            return
        }
        if asksAI && !aiIsDefault && selectedIndex == results.count {
            askAI()
            return
        }
        let resultIndex = selectedIndex - (asksAI && aiIsDefault ? 1 : 0)
        guard results.indices.contains(resultIndex) else {
            if asksAI { askAI() }
            return
        }
        results[resultIndex].open(using: model)
        close()
    }

    private func askAIButton(index: Int) -> some View {
        Button(action: askAI) {
            HStack(spacing: 14) {
                Image(systemName: "sparkles")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 42, height: 42)
                    .background(theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ask Hanasand AI")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.text)
                    Text("Use AI for questions, actions, or ambiguous matches")
                        .font(.system(size: 13))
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
        .id("ask-ai")
        .onHover { hovering in if hovering { selectedIndex = index } }
    }

    private func askAI() {
        let prompt = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        isAskingAI = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            chatFocused = true
            model.submitAIChatPrompt(prompt)
        }
    }

    private static func isUnsafeShortcutRoute(_ path: String) -> Bool {
        let lowercased = path.lowercased()
        return ["/logout", "/auth/callback", "/oauth/callback", "/identity/callback"].contains(lowercased)
    }

    private static func title(for path: String) -> String {
        let component = path.split(separator: "/").last.map(String.init) ?? "Home"
        let words = component
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { $0.capitalized }
        return words.isEmpty ? "Home" : words.joined(separator: " ")
    }

    private static func path(for section: DesktopSection) -> String {
        switch section {
        case .command: "/ai/workspace"
        case .control: "/control"
        case .dashboard: "/dashboard"
        case .browser: "/browser"
        case .ide: "/ide"
        case .mail: "/mail"
        case .documents: "/documents/scanner"
        case .images: "/images/library"
        case .server: "/system/hosts"
        case .updates: "/system/updates"
        case .settings: "/profile"
        }
    }

    private static func icon(for path: String) -> String {
        let value = path.lowercased()
        if value.contains("vm") || value.contains("host") || value.contains("system") { return "server.rack" }
        if value.contains("mail") { return "envelope" }
        if value.contains("image") || value.contains("album") { return "photo.on.rectangle.angled" }
        if value.contains("document") || value.contains("scan") { return "doc.viewfinder" }
        if value.contains("log") { return "doc.text.magnifyingglass" }
        if value.contains("organization") || value.contains("team") { return "building.2" }
        if value.contains("rule") || value.contains("security") { return "checkmark.shield" }
        return "arrow.up.right.square"
    }

    private func close() {
        isPresented = false
    }
}
