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

extension Hanasand {
    @CommandsBuilder var controlCommands: some Commands {
        CommandMenu(model.selectedLanguage.locale.desktopText("Control")) {
        Button(model.selectedLanguage.locale.desktopText("Open Control")) {
        model.selectedSection = .control
        model.focusCommand.toggle()
        }
        .keyboardShortcut("0", modifiers: [.command, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("Run Prompt")) {
        model.submitPrompt()
        }
        .keyboardShortcut(.return, modifiers: [.command])
        .disabled(model.selectedSection != .control || model.routeSearchPresented || model.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isRunning)
        
        Button(model.selectedLanguage.locale.desktopText("Approve Pending Action")) {
        model.approvePendingAction()
        }
        .keyboardShortcut(.return, modifiers: [.command, .shift])
        .disabled(model.selectedSection != .control || model.routeSearchPresented || model.pendingApproval == nil || model.pendingApproval?.kind == .blocked)
        
        Button(model.selectedLanguage.locale.desktopText("Cancel Pending Action")) {
        model.cancelPendingApproval()
        }
        .keyboardShortcut(.escape, modifiers: [.command])
        .disabled(model.selectedSection != .control || model.routeSearchPresented || model.pendingApproval == nil)
        
        Divider()
        
        Button(model.selectedLanguage.locale.desktopText("Refresh This Mac")) {
        Task { await model.refreshLocalStatus() }
        }
        .keyboardShortcut("m", modifiers: [.command, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("Server Logs")) {
        Task { await model.checkServerLogs() }
        }
        .keyboardShortcut("l", modifiers: [.command, .control])
        
        Button(model.selectedLanguage.locale.desktopText("Health Check")) {
        Task { await model.checkServerReachability() }
        }
        .keyboardShortcut("h", modifiers: [.command, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("Copy Server Diagnostics")) {
        model.copyServerDiagnostics()
        }
        .keyboardShortcut("d", modifiers: [.command, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("Start Server")) {
        Task { await model.runServerAction(model.settings.serverStartPath) }
        }
        
        Button(model.selectedLanguage.locale.desktopText("Stop Server...")) {
        model.requestStopServerApproval()
        model.selectedSection = .control
        }
        .disabled(model.routeSearchPresented || model.pendingApproval != nil)
        
        Divider()
        
        Button(model.selectedLanguage.locale.desktopText("VPN")) {
        model.openVPN()
        }
        }
    }
}
