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
    @CommandsBuilder var mailCommands: some Commands {
        CommandMenu(model.selectedLanguage.locale.desktopText("Mail")) {
        Button(model.selectedLanguage.locale.desktopText("Open Mail")) {
        model.openNativeDashboard(path: "/mail", label: "Mail")
        }
        .keyboardShortcut("1", modifiers: [.command, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("Refresh Mail")) {
        Task { await model.loadMailOverview() }
        }
        .keyboardShortcut("r", modifiers: [.command, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("New Message")) {
        model.mailComposerExpanded = true
        }
        .keyboardShortcut("n", modifiers: [.command, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("Mark Read/Unread")) {
        Task { await model.toggleSelectedMailReadState() }
        }
        .keyboardShortcut("u", modifiers: [.command, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("Flag/Unflag")) {
        Task { await model.toggleSelectedMailFlagState() }
        }
        .keyboardShortcut("l", modifiers: [.command, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("Archive")) {
        Task { await model.runSelectedMailAction("archive") }
        }
        .keyboardShortcut("e", modifiers: [.command, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("Reply")) {
        model.composeReplyToSelectedMail()
        }
        .keyboardShortcut("r", modifiers: [.command, .option])
        
        Button(model.selectedLanguage.locale.desktopText("Reply All")) {
        model.composeReplyAllToSelectedMail()
        }
        .keyboardShortcut("r", modifiers: [.command, .option, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("Forward")) {
        model.composeForwardSelectedMail()
        }
        .keyboardShortcut("f", modifiers: [.command, .option])
        
        Button(model.selectedLanguage.locale.desktopText("Move to Trash")) {
        Task { await model.runSelectedMailAction("trash") }
        }
        .keyboardShortcut(.delete, modifiers: [.command])
        }
    }
}
