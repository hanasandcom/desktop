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

enum DashboardActionCategory: String, CaseIterable, Identifiable {
    case workspace = "Workspace"
    case administration = "Administration"
    case shortcuts = "Shortcuts"

    var id: String { rawValue }

    @MainActor
    func actions(in model: DesktopAgentModel) -> [DesktopAction] {
        switch self {
        case .workspace: model.dashboardActions
        case .administration: model.adminActions
        case .shortcuts: model.quickAppActions
        }
    }
}

enum DashboardActionSearch {
    static func matches(_ query: String, in actions: [DesktopAction], locale: Locale? = nil) -> [DesktopAction] {
        let query = normalize(query)
        guard !query.isEmpty else { return actions }

        return actions
            .enumerated()
            .filter { _, action in
                [action.title, action.subtitle].contains { value in
                    normalize(value).contains(query) || normalize(locale?.desktopText(value) ?? value).contains(query)
                }
            }
            .sorted { lhs, rhs in
                let left = rank(lhs.element, for: query, locale: locale)
                let right = rank(rhs.element, for: query, locale: locale)
                return left == right ? lhs.offset < rhs.offset : left < right
            }
            .map(\.element)
    }

    static func completion(for query: String, in actions: [DesktopAction], locale: Locale? = nil) -> DesktopAction? {
        let query = normalize(query)
        guard !query.isEmpty else { return nil }
        return actions.first { normalize($0.title).hasPrefix(query) || normalize(locale?.desktopText($0.title) ?? $0.title).hasPrefix(query) }
    }

    static func exactMatch(for query: String, in actions: [DesktopAction], locale: Locale? = nil) -> DesktopAction? {
        let query = normalize(query)
        guard !query.isEmpty else { return nil }
        return actions.first { normalize($0.title) == query || normalize(locale?.desktopText($0.title) ?? $0.title) == query }
    }

    private static func rank(_ action: DesktopAction, for query: String, locale: Locale?) -> Int {
        min(rank(normalize(action.title), query), rank(normalize(locale?.desktopText(action.title) ?? action.title), query))
    }

    private static func rank(_ title: String, _ query: String) -> Int {
        if title == query { return 0 }
        if title.hasPrefix(query) { return 1 }
        if title.contains(query) { return 2 }
        return 3
    }

    private static func normalize(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct DashboardWorkspace: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    @Environment(\.locale) private var locale
    @State private var selectedCategory: DashboardActionCategory = .workspace
    @State private var searchText = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        if model.selectedDashboardPath == nil {
            FeatureWorkspace(title: "Dashboard", subtitle: "") {
                VStack(alignment: .leading, spacing: 18) {
                    searchField

                    if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        categoryTabs
                        ActionGrid(actions: selectedCategory.actions(in: model))
                    } else {
                        searchResults
                    }
                }
            }
        } else {
            NativeDashboardDetail()
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(theme.textSecondary)

            TextField("Search tools and pages", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .regular))
                .focused($searchFocused)
                .onSubmit(openFirstMatch)
                .onKeyPress(.tab) {
                    completeOrOpenFirstMatch()
                    return .handled
                }
                .accessibilityLabel("Search dashboard")

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 13)
        .frame(height: 42)
        .background(theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(theme.divider, lineWidth: 1)
        }
        .padding(.bottom, 20)
    }

    private var categoryTabs: some View {
        HStack(spacing: 8) {
            ForEach(DashboardActionCategory.allCases) { category in
                let count = category.actions(in: model).count
                Button {
                    selectedCategory = category
                } label: {
                    HStack(spacing: 7) {
                        Text(LocalizedStringKey(category.rawValue))
                            .lineLimit(1)
                        Text("\(count)")
                            .font(.system(size: 11, weight: .regular, design: .rounded))
                            .foregroundStyle(selectedCategory == category ? theme.textSecondary : theme.textTertiary)
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(selectedCategory == category ? theme.text : theme.textSecondary)
                    .padding(.horizontal, 13)
                    .frame(height: 34)
                    .background(selectedCategory == category ? theme.cardRaised : Color.clear)
                    .clipShape(Capsule())
                    .overlay {
                        Capsule().stroke(theme.divider.opacity(selectedCategory == category ? 0.9 : 0.5), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selectedCategory == category ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        let results = DashboardActionSearch.matches(searchText, in: allActions, locale: locale)
        if results.isEmpty {
            NativeEmptyState(
                title: "No matching tools",
                message: "Try a different name or keyword."
            )
        } else {
            DashboardSectionHeader(title: "Matches", subtitle: "\(results.count)")
            ActionGrid(actions: results)
        }
    }

    private var allActions: [DesktopAction] {
        DashboardActionCategory.allCases.flatMap { $0.actions(in: model) }
    }

    private func completeOrOpenFirstMatch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = DashboardActionSearch.matches(query, in: allActions, locale: locale)
        guard !results.isEmpty else { return }

        if let exact = DashboardActionSearch.exactMatch(for: query, in: results, locale: locale) {
            exact.perform(with: model)
            return
        }
        if let completion = DashboardActionSearch.completion(for: query, in: results, locale: locale) {
            searchText = locale.desktopText(completion.title)
            return
        }
        results[0].perform(with: model)
    }

    private func openFirstMatch() {
        guard let action = DashboardActionSearch.matches(searchText, in: allActions, locale: locale).first else { return }
        action.perform(with: model)
    }
}
