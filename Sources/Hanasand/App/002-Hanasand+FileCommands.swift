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
    @CommandsBuilder var fileCommands: some Commands {
        CommandGroup(after: .newItem) {
        Button(model.selectedLanguage.locale.desktopText("Import Document Pages...")) {
        model.selectedSection = .documents
        model.importDocumentPages()
        }
        .keyboardShortcut("o", modifiers: [.command])
        
        Button(model.selectedLanguage.locale.desktopText("Import Images...")) {
        model.selectedSection = .images
        model.importImagesForReview()
        }
        .keyboardShortcut("i", modifiers: [.command, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("Choose Upload File...")) {
        model.openNativeDashboard(path: "/dashboard/files", label: "Files")
        model.chooseUploadFile()
        }
        .keyboardShortcut("u", modifiers: [.command, .control])
        
        Button(model.selectedLanguage.locale.desktopText("Export Document PDF...")) {
        model.selectedSection = .documents
        model.exportDocumentPDF()
        }
        .keyboardShortcut("e", modifiers: [.command, .option])
        .disabled(model.documentPages.isEmpty)
        }
    }
}
