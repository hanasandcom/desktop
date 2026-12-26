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
    @CommandsBuilder var documentCommands: some Commands {
        CommandMenu(model.selectedLanguage.locale.desktopText("Documents")) {
        Button(model.selectedLanguage.locale.desktopText("Open Documents")) {
        model.selectedSection = .documents
        }
        .keyboardShortcut("d", modifiers: [.command, .option])
        
        Button(model.selectedLanguage.locale.desktopText("Import Pages...")) {
        model.selectedSection = .documents
        model.importDocumentPages()
        }
        .keyboardShortcut("o", modifiers: [.command, .option])
        
        Button(model.selectedLanguage.locale.desktopText("Export PDF...")) {
        model.selectedSection = .documents
        model.exportDocumentPDF()
        }
        .keyboardShortcut("p", modifiers: [.command, .option])
        .disabled(model.documentPages.isEmpty)
        
        Button(model.selectedLanguage.locale.desktopText("Reveal Last Export")) {
        model.revealExportedDocument()
        }
        .disabled(model.exportedDocumentPath.isEmpty)
        
        Divider()
        
        Button(model.selectedLanguage.locale.desktopText("Clear Pages...")) {
        model.requestClearDocumentsApproval()
        model.selectedSection = .control
        }
        .disabled(model.selectedSection != .documents || model.routeSearchPresented || model.pendingApproval != nil || model.documentPages.isEmpty)
        }
    }
}
