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

enum NotesNativePanelLayout {
    static let stackedBreakpoint: CGFloat = 720
    static let analyticsColumnBreakpoint: CGFloat = 1_020
    static let analyticsSidebarWidth: CGFloat = 210

    static func usesStackedLayout(contentWidth: CGFloat) -> Bool {
        contentWidth < stackedBreakpoint
    }

    static func sidebarWidth(contentWidth: CGFloat) -> CGFloat {
        min(260, max(200, contentWidth * 0.32))
    }
}

enum NotesAnalyticsPresentation {
    static func wordCount(_ content: String) -> Int {
        var words = 0
        var insideWord = false
        var hasWord = false
        for scalar in content.unicodeScalars {
            if isWebsiteWhitespace(scalar) {
                insideWord = false
            } else if !insideWord {
                words += 1
                insideWord = true
                hasWord = true
            }
        }
        // The website trims before splitting, so whitespace-only content has no words.
        return hasWord ? words : 0
    }

    static func recentNotes(_ notes: [DashboardNote], query: String, limit: Int = 4) -> [DashboardNote] {
        let filtered = NotesSearch.filter(notes, query: query)
        return filtered.sorted { timestamp($0.updatedAt) > timestamp($1.updatedAt) }.prefix(max(0, limit)).map { $0 }
    }

    static func updatedLabel(for note: DashboardNote?) -> String {
        guard let note else { return "New note" }
        return formatDateText(note.updatedAt, fallback: note.source)
    }

    private static func timestamp(_ value: String?) -> Date {
        guard let value, !value.isEmpty else { return .distantPast }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? .distantPast
    }

    private static func isWebsiteWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0009...0x000D, 0x0020, 0x00A0, 0x1680, 0x2000...0x200A,
             0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
            return true
        default:
            return false
        }
    }
}

struct NotesNativePanel: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    @State private var searchQuery = ""
    @State private var showNotes = false
    @State private var isConfirmingDelete = false
    @State private var isSyncingDrafts = false
    @State private var noteSyncStatus: DashboardNoteDraftSyncStatus = .idle

    private var noteDraftSyncKey: String {
        [model.userIDForRequests, String(model.hasHanasandAuth), model.selectedNoteID, model.noteDraftTitle, model.noteDraftContent]
            .joined(separator: "\u{0}")
    }

    private var noteSyncStatusLabel: String {
        if isSyncingDrafts { return "Syncing…" }
        if model.noteSaveConflict || noteSyncStatus == .conflict { return "Review the conflict to continue." }
        switch noteSyncStatus {
        case .failed:
            return "Sync failed. Your draft is still saved on this Mac."
        case .synced:
            return "Synced with Hanasand."
        case .idle, .pending:
            return "Waiting to sync."
        case .conflict:
            return "Review the conflict to continue."
        }
    }

    private var noteSyncStatusIsFailure: Bool {
        if case .failed = noteSyncStatus { return true }
        return false
    }

    private var visibleNotes: [DashboardNote] {
        NotesSearch.filter(model.notes, query: searchQuery)
    }

    private var hasSavedLocalDraft: Bool {
        guard !model.isVisualFixture else { return false }
        let draftID = model.selectedNoteID.isEmpty ? DashboardNoteDraftStore.newNoteID : model.selectedNoteID
        return DashboardNoteDraftStore().draft(noteID: draftID, for: model.userIDForRequests) != nil
    }

    private var hasPendingNoteDrafts: Bool {
        !model.isVisualFixture && !DashboardNoteDraftStore().drafts(for: model.userIDForRequests).isEmpty
    }

    var body: some View {
        GeometryReader { geometry in
            let compact = NotesNativePanelLayout.usesStackedLayout(contentWidth: geometry.size.width)
            VStack(alignment: .leading, spacing: 10) {
                toolbar(compact: compact)
                if hasPendingNoteDrafts || hasSavedLocalDraft {
                    syncStatus
                }
                HStack(alignment: .top, spacing: 16) {
                    if !compact && !model.notes.isEmpty {
                        notesSidebar
                            .frame(width: NotesNativePanelLayout.sidebarWidth(contentWidth: geometry.size.width))
                        Divider()
                    }
                    noteEditor
                }
            }
        }
        .containerRelativeFrame(.vertical) { height, _ in
            max(model.noteSaveConflict ? 650 : 380, height - 110)
        }
        .alert("Delete this note?", isPresented: $isConfirmingDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                Task { await model.deleteSelectedNote() }
            }
        } message: {
            Text("This permanently deletes the shared note. Any unsaved local draft for it will also be removed.")
        }
        .task(id: noteDraftSyncKey) {
            guard !model.isVisualFixture, hasPendingNoteDrafts, !model.noteSaveConflict else { return }
            do {
                try await Task.sleep(nanoseconds: 1_200_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled, hasPendingNoteDrafts, !model.noteSaveConflict else { return }
            isSyncingDrafts = true
            noteSyncStatus = await model.syncPendingNoteDrafts()
            isSyncingDrafts = false
        }
    }

    private func toolbar(compact: Bool) -> some View {
        HStack(spacing: 12) {
            if compact && !model.notes.isEmpty {
                Button("Browse notes", systemImage: "sidebar.left") { showNotes.toggle() }
                    .labelStyle(.iconOnly)
                    .help("Browse notes")
                    .popover(isPresented: $showNotes) { notesSidebar.padding().frame(width: 300, height: 380) }
            }
            Button("New note", systemImage: "square.and.pencil") { model.newNoteDraft() }
                .help("New note")
            Spacer(minLength: 0)
            if !model.noteDraftContent.isEmpty || !model.notes.isEmpty {
                Menu {
                    if !model.noteDraftContent.isEmpty {
                        Text("Words: \(NotesAnalyticsPresentation.wordCount(model.noteDraftContent))")
                    }
                    if let selected = model.notes.first(where: { $0.id == model.selectedNoteID }) {
                        Text("Updated: \(NotesAnalyticsPresentation.updatedLabel(for: selected))")
                    }
                    if !model.notes.isEmpty {
                        Section("Recent") {
                            ForEach(NotesAnalyticsPresentation.recentNotes(model.notes, query: searchQuery)) { note in
                                Button(note.title.isEmpty ? "Untitled" : note.title) { model.selectNote(note) }
                            }
                        }
                    }
                } label: { Label("Note details", systemImage: "info.circle") }
                .labelStyle(.iconOnly).menuStyle(.borderlessButton).fixedSize().help("Note details")
            }
            if !model.selectedNoteID.isEmpty {
                Button("Delete", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
                    .labelStyle(.iconOnly)
                    .help("Delete")
            }
            Button("Save", systemImage: "checkmark") { Task { await model.saveNoteDraft() } }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model.noteSaveConflict || (model.selectedNoteID.isEmpty &&
                    model.noteDraftTitle.isEmpty && model.noteDraftContent.isEmpty))
        }
        .controlSize(.small)
    }

    private var syncStatus: some View {
        HStack {
            if hasSavedLocalDraft && !noteSyncStatusIsFailure {
                Text("Draft saved on this Mac")
            }
            Text(noteSyncStatusLabel)
                .foregroundStyle(noteSyncStatusIsFailure ? theme.danger : theme.textSecondary)
            if !model.noteSaveConflict && !isSyncingDrafts {
                Button("Retry sync") {
                    Task {
                        isSyncingDrafts = true
                        noteSyncStatus = await model.syncPendingNoteDrafts()
                        isSyncingDrafts = false
                    }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(theme.textSecondary)
    }

    private var notesSidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search notes", text: $searchQuery)
                .textFieldStyle(.roundedBorder)
            let notes = visibleNotes
            if notes.isEmpty {
                Text("No matching notes").foregroundStyle(theme.textSecondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(notes) { note in
                        Button {
                            model.selectNote(note)
                            showNotes = false
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(note.title.isEmpty ? "Untitled" : note.title)
                                    .font(.headline).foregroundStyle(theme.text)
                                Text(formatDateText(note.updatedAt, fallback: note.source))
                                    .font(.caption).foregroundStyle(theme.textSecondary)
                            }
                            .lineLimit(1)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .background(model.selectedNoteID == note.id ? theme.sidebarSelected : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(model.selectedNoteID == note.id ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var noteEditor: some View {
            VStack(alignment: .leading, spacing: 12) {
                if model.noteSaveConflict {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(LocalizedStringKey(model.noteConflictServerNote == nil ? "This note was deleted on the website." : "This note has a newer website version."))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.danger)
                        Text("Your local draft is preserved. Review the website version or save your draft as a separate note.")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.textSecondary)
                        if let serverNote = model.noteConflictServerNote {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Website version · \(serverNote.title.isEmpty ? "Untitled" : serverNote.title)")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(theme.text)
                                ScrollView {
                                    Text(serverNote.content.isEmpty ? "(Empty note)" : serverNote.content)
                                        .font(.system(size: 11))
                                        .foregroundStyle(theme.textSecondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                }
                                .frame(maxHeight: 120)
                            }
                            .padding(9)
                            .background(theme.field)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        HStack {
                            if model.noteConflictServerNote != nil {
                                ActionButton(title: "Use website version", icon: "arrow.uturn.backward") {
                                    model.useWebsiteNoteVersion()
                                }
                            }
                            ActionButton(title: "Save draft as new note", icon: "doc.badge.plus") {
                                Task { await model.saveNoteConflictAsNewNote() }
                            }
                        }
                    }
                    .padding(12)
                    .background(theme.cardRaised)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                TextField("Title", text: Binding(
                    get: { model.noteDraftTitle },
                    set: { model.updateNoteDraftTitle($0) }
                ))
                    .textFieldStyle(.plain)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(theme.text)
                    .padding(14)
                    .background(theme.field)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

                TextEditor(text: Binding(
                    get: { model.noteDraftContent },
                    set: { model.updateNoteDraftContent($0) }
                ))
                    .font(.system(size: 14))
                    .foregroundStyle(theme.text)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 140, maxHeight: .infinity)
                    .accessibilityLabel("Note content")
                    .background(theme.field)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
    }
}
