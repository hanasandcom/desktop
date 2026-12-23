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
        let draftID = model.selectedNoteID.isEmpty ? DashboardNoteDraftStore.newNoteID : model.selectedNoteID
        return DashboardNoteDraftStore().draft(noteID: draftID, for: model.userIDForRequests) != nil
    }

    private var hasPendingNoteDrafts: Bool {
        !DashboardNoteDraftStore().drafts(for: model.userIDForRequests).isEmpty
    }

    var body: some View {
        GeometryReader { geometry in
            Group {
                if geometry.size.width >= NotesNativePanelLayout.analyticsColumnBreakpoint {
                    HStack(alignment: .top, spacing: 16) {
                        notesSidebar
                            .frame(width: NotesNativePanelLayout.sidebarWidth(contentWidth: geometry.size.width), alignment: .topLeading)
                        noteEditor
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        notesAnalytics(compact: false)
                            .frame(width: NotesNativePanelLayout.analyticsSidebarWidth, alignment: .topLeading)
                    }
                } else if !NotesNativePanelLayout.usesStackedLayout(contentWidth: geometry.size.width) {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .top, spacing: 16) {
                            notesSidebar
                                .frame(width: NotesNativePanelLayout.sidebarWidth(contentWidth: geometry.size.width), alignment: .topLeading)
                            noteEditor
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        notesAnalytics(compact: true)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        notesSidebar
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        noteEditor
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        notesAnalytics(compact: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minHeight: 460)
        .alert("Delete this note?", isPresented: $isConfirmingDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                Task { await model.deleteSelectedNote() }
            }
        } message: {
            Text("This permanently deletes the shared note. Any unsaved local draft for it will also be removed.")
        }
        .task(id: noteDraftSyncKey) {
            guard hasPendingNoteDrafts, !model.noteSaveConflict else { return }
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

    private var notesSidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
                ActionButton(title: "New note", icon: "plus") {
                    model.newNoteDraft()
                }
                if hasPendingNoteDrafts {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(noteSyncStatusLabel)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(noteSyncStatusIsFailure ? theme.danger : theme.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !model.noteSaveConflict && !isSyncingDrafts {
                            Button("Retry sync") {
                                Task {
                                    isSyncingDrafts = true
                                    noteSyncStatus = await model.syncPendingNoteDrafts()
                                    isSyncingDrafts = false
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(theme.accent)
                        }
                    }
                    .padding(.horizontal, 2)
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(theme.textTertiary)
                    TextField("Search title or content", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .accessibilityLabel("Search notes")
                }
                .padding(10)
                .background(theme.field)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                ForEach(visibleNotes) { note in
                    Button {
                        model.selectNote(note)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(note.title.isEmpty ? "Untitled" : note.title)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(theme.text)
                                .lineLimit(1)
                            Text(formatDateText(note.updatedAt, fallback: note.source))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.textTertiary)
                                .lineLimit(1)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(model.selectedNoteID == note.id ? theme.sidebarSelected : theme.cardRaised)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                if visibleNotes.isEmpty {
                    CompactInfoCard(
                        title: model.notes.isEmpty ? "No notes" : "No matching notes",
                        lines: [model.notes.isEmpty ? "Create the first shared desktop note." : "Try another title or content search."]
                    )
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
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 360)
                    .background(theme.field)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(LocalizedStringKey(model.selectedNoteID.isEmpty ? "New note" : "Editing note"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.textTertiary)
                        if hasSavedLocalDraft {
                            Text("Draft saved on this Mac")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.textTertiary)
                        }
                    }
                    Spacer()
                    if !model.selectedNoteID.isEmpty {
                        ActionButton(title: "Delete", icon: "trash", tone: .danger) {
                            isConfirmingDelete = true
                        }
                    }
                    ActionButton(title: "Save", icon: "checkmark") {
                        Task { await model.saveNoteDraft() }
                    }
                    .disabled(model.noteSaveConflict)
                }
                if hasSavedLocalDraft {
                    Text(noteSyncStatusLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(noteSyncStatusIsFailure ? theme.danger : theme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
    }

    private func notesAnalytics(compact: Bool) -> some View {
        let selected = model.notes.first { $0.id == model.selectedNoteID }
        let recent = NotesAnalyticsPresentation.recentNotes(model.notes, query: searchQuery)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Notes")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.text)
            if compact {
                HStack(alignment: .top, spacing: 10) {
                    analyticsFact(label: "Notes", value: String(model.notes.count))
                    analyticsFact(label: "Words", value: String(NotesAnalyticsPresentation.wordCount(model.noteDraftContent)))
                    analyticsFact(label: "Updated", value: NotesAnalyticsPresentation.updatedLabel(for: selected))
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    analyticsFact(label: "Notes", value: String(model.notes.count))
                    analyticsFact(label: "Words", value: String(NotesAnalyticsPresentation.wordCount(model.noteDraftContent)))
                    analyticsFact(label: "Updated", value: NotesAnalyticsPresentation.updatedLabel(for: selected))
                }
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("Recent")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(theme.textTertiary)
                ForEach(recent) { note in
                    Button {
                        model.selectNote(note)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(note.title.isEmpty ? "Untitled" : note.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.text)
                                .lineLimit(1)
                            Text(formatDateText(note.updatedAt, fallback: note.source))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(theme.textTertiary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if recent.isEmpty, !model.notes.isEmpty {
                    Text("Search has no matches.")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.textTertiary)
                }
            }
            .padding(10)
            .background(theme.cardRaised)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(theme.field)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func analyticsFact(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(theme.textTertiary)
            Text(value)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(theme.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(value)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.cardRaised)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
