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

enum MailNativePanelLayout {
    static let stackedBreakpoint: CGFloat = 560
    static let originalColumnsBreakpoint: CGFloat = 660
    static let expandedColumnsBreakpoint: CGFloat = 1120
    static let horizontalChromeWidth: CGFloat = 34
    static let quickFilterMinimumColumnWidth: CGFloat = 160

    enum Mode: Equatable { case stacked, compact, expanded }

    static func mode(contentWidth: CGFloat) -> Mode {
        if contentWidth >= expandedColumnsBreakpoint { return .expanded }
        if contentWidth >= stackedBreakpoint { return .compact }
        return .stacked
    }

    static func compactSidebarWidth(contentWidth: CGFloat) -> CGFloat {
        min(238, max(170, contentWidth * 0.24))
    }

    static func compactPaneWidths(contentWidth: CGFloat) -> (mailboxes: CGFloat, messages: CGFloat, reader: CGFloat) {
        let paneWidth = max(0, contentWidth - horizontalChromeWidth)
        let mailboxes = min(238, max(120, paneWidth * 0.23))
        let messages = min(440, max(180, paneWidth * 0.34))
        return (mailboxes, messages, max(0, paneWidth - mailboxes - messages))
    }
}

extension MailNativePanel {

    var overview: MailOverviewEnvelope? { model.mailOverview }

    var selectedMessage: MailOverviewEnvelope.Message? { model.selectedMailMessage }

    @ViewBuilder var body: some View {
        #if DEBUG
        if let reviewSurface, let overview {
            Group {
                switch reviewSurface {
                case .setup: setupContent
                case .compose: ScrollView { composeSheet(overview).padding() }
                case .folders: mailboxSidebar(overview)
                }
            }.background(theme.background)
        } else {
            inbox
        }
        #else
        inbox
        #endif
    }

    private var setupContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                accountSetupPanel
                if let overview {
                    Divider()
                    mailboxTools
                    filtersPanel(overview)
                }
            }.padding()
        }
    }

    private var inbox: some View {
        VStack(alignment: .leading, spacing: 6) {
            headerBar
            if !model.mailBackgroundIssue.isEmpty {
                Label(model.mailBackgroundIssue, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(theme.danger)
            }
            if let overview {
                threadedMessageList(overview)
            } else if model.mailBackgroundIssue.isEmpty {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(showsMessageReader ? 0 : 1)
        .allowsHitTesting(!showsMessageReader)
        .accessibilityHidden(showsMessageReader)
        .overlay {
            if showsMessageReader, let overview {
                messageReader(overview)
            }
        }
        .sheet(isPresented: $showAccountSetup) {
            VStack(alignment: .trailing) {
                Button("Done") { showAccountSetup = false }.keyboardShortcut(.cancelAction)
                setupContent
            }.padding().frame(width: 480, height: 500)
        }
        .sheet(isPresented: $showsMailReminders) {
            MailRemindersView(mailboxUser: overview?.mailboxUser ?? "")
        }
        .sheet(isPresented: $model.mailComposerExpanded) {
            if let overview {
                VStack(alignment: .trailing) {
                    Button("Close") { model.mailComposerExpanded = false }
                        .keyboardShortcut(.cancelAction)
                    ScrollView { composeSheet(overview) }
                }.padding().frame(minWidth: 480, minHeight: 440)
            } else {
                Button("Close") { model.mailComposerExpanded = false }.padding()
            }
        }
        .task(id: scenePhase) {
            guard !model.isVisualFixture, scenePhase == .active else { return }
            while !Task.isCancelled {
                await model.loadMailOverview(silent: true)
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
            }
        }
        .task(id: "\(overview?.mailboxUser ?? "")|\(overview?.selectedMessage?.id ?? "")") {
            guard !model.isVisualFixture else { return }
            await loadSelectedMessageReputation()
        }
        .task(id: "\(overview?.mailboxUser ?? "")|\(selectedMessage?.id ?? "")") {
            guard !model.isVisualFixture else { return }
            await loadSelectedMessageReactions()
        }
        .task(id: "\(searchText)|\(model.selectedMailAccountUser)|\(model.selectedMailboxID)") {
            guard !model.isVisualFixture else { return }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else {
                if !model.mailSearchQuery.isEmpty || model.mailSearchPending || !model.mailSearchError.isEmpty {
                    model.resetMailSearch()
                }
                return
            }
            model.resetMailSearch()
            model.mailSearchPending = true
            do {
                try await Task.sleep(nanoseconds: 250_000_000)
            } catch {
                return
            }
            await model.searchMail(query)
        }
    }

    var headerBar: some View {
        HStack(spacing: 8) {
            mailIcon("Mailboxes", "sidebar.left") { showsMailboxNavigation.toggle() }
                .disabled(overview == nil)
                .popover(isPresented: $showsMailboxNavigation) {
                    if let overview {
                        mailboxSidebar(overview)
                    }
                }
            ViewThatFits(in: .horizontal) {
                HStack {
                    if let box = overview?.mailboxes.first(where: { $0.id == model.selectedMailboxID }) {
                        Text(box.displayName).font(.headline).lineLimit(1)
                    }
                    filterPicker.pickerStyle(.segmented)
                }.fixedSize()
                filterPicker.pickerStyle(.segmented).fixedSize()
                filterPicker.pickerStyle(.menu)
            }
            Spacer(minLength: 0)
            mailIcon("Reminders", "bell") { showsMailReminders = true }
                .disabled(overview == nil)
            mailIcon(showSearch ? "Close search" : "Search mail", "magnifyingglass") {
                showSearch.toggle()
                if !showSearch { searchText = "" }
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(overview == nil)
            mailIcon("Compose", "square.and.pencil") {
                model.mailComposerExpanded = true
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(model.mailSendIsInFlight || overview?.canSend != true)
            Menu {
                Button("Setup", systemImage: "gearshape") { showAccountSetup = true }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
        }
        .controlSize(.small)
        .disabled(showsMessageReader)
        .padding(.vertical, 3)
    }

    private var filterPicker: some View {
        Picker("Filter messages", selection: $quickFilter) {
            ForEach(MailQuickFilter.allCases.filter { $0 != .attachments }) { filter in
                Text(LocalizedStringKey(filter.title)).tag(filter)
            }
        }
        .labelsHidden()
    }

    func mailIcon(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(LocalizedStringKey(title))
        .accessibilityLabel(LocalizedStringKey(title))
    }
}
