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

struct AIWorkspace: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.desktopTheme) var theme
    let commandFocused: FocusState<Bool>.Binding

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if model.aiInlineBrowserVisible, let tab = model.aiBrowserTab {
                        AIChatBrowserPreview(tab: tab)
                            .frame(height: 260)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    Transcript()
                    ChangedFilesDock()
                    CommandDock(commandFocused: commandFocused)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if model.aiRightRailMode != .hidden {
                    AIRightRail(mode: model.aiRightRailMode)
                        .frame(width: model.aiRightRailMode == .compact ? 62 : 292)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(theme.background)
        .onAppear { model.openChatDraft() }
        .task(id: ObjectIdentifier(model.aiDraft)) { await model.aiDraft.watch() }
        .task {
            guard !model.isVisualFixture else { return }
            await model.loadAIPage()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
                model.checkChatSocket()
                if model.pendingChatReply != nil { await model.refreshSelectedAIConversationFromServer() }
            }
        }
    }

    var chatPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if model.aiMessages.isEmpty {
                    EmptyAIChatCard()
                        .frame(maxWidth: .infinity, minHeight: 420, alignment: .center)
                } else {
                    ForEach(model.aiMessages) { message in
                        AIMessageBubble(message: message)
                    }
                    if let edit = model.pendingIDEEdit {
                        AIPendingEditPanel(edit: edit)
                            .frame(maxWidth: 760, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: 980, alignment: .leading)
            .padding(.horizontal, 42)
            .padding(.vertical, 30)
            .frame(maxWidth: .infinity, alignment: .center)
            .frame(minHeight: 520)
        }
        .background(theme.background)
    }

    var composer: some View {
        HStack(spacing: 10) {
            TextField("Ask Hanasand AI to build, inspect, debug, scaffold, or ship something...", text: Binding(get: { model.aiDraft.text }, set: { model.aiDraft.text = $0 }), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(theme.text)
                .lineLimit(1)
                .focused(commandFocused)
                .onSubmit {
                    model.submitAIChatPrompt()
                }

            Button {
                model.submitAIChatPrompt()
            } label: {
                Image(systemName: model.isRunning ? "circle.dotted" : "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(theme.background)
                    .frame(width: 38, height: 38)
                    .background(theme.text.opacity(model.isRunning ? 0.58 : 0.92))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(model.isRunning || model.aiDraft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: 980, minHeight: 56, alignment: .center)
        .background(theme.card.opacity(0.9))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(theme.divider.opacity(0.7), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 24, x: 0, y: 18)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 42)
        .padding(.bottom, 22)
    }
}
