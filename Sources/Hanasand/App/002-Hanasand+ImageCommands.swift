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
    @CommandsBuilder var imageCommands: some Commands {
        CommandMenu(model.selectedLanguage.locale.desktopText("Images")) {
        Button(model.selectedLanguage.locale.desktopText("Open Images")) {
        model.selectedSection = .images
        }
        .keyboardShortcut("i", modifiers: [.command, .option])
        
        Button(model.selectedLanguage.locale.desktopText("Import Images...")) {
        model.selectedSection = .images
        model.importImagesForReview()
        }
        .keyboardShortcut("i", modifiers: [.command, .shift])
        
        Button(model.selectedLanguage.locale.desktopText("Keep Current")) {
        model.decideCurrentImage(.keep)
        }
        .keyboardShortcut(.rightArrow, modifiers: [.command])
        .disabled(model.currentImageReviewItem == nil)
        
        Button(model.selectedLanguage.locale.desktopText("Discard Current")) {
        model.decideCurrentImage(.discard)
        }
        .keyboardShortcut(.leftArrow, modifiers: [.command])
        .disabled(model.currentImageReviewItem == nil)
        
        Button(model.selectedLanguage.locale.desktopText("Undo Image Decision")) {
        model.undoImageDecision()
        }
        .keyboardShortcut(
            DesktopUndoShortcutRouting.commandShiftZTarget(section: model.selectedSection, dashboardPath: model.selectedDashboardPath) == .undoImageDecision
                ? KeyboardShortcut("z", modifiers: [.command, .shift])
                : nil
        )
        
        Button(model.selectedLanguage.locale.desktopText("Reveal Current Image")) {
        model.revealCurrentImage()
        }
        .disabled(model.currentImageReviewItem == nil)
        
        Divider()
        
        Button(model.selectedLanguage.locale.desktopText("Trash Marked...")) {
        model.requestTrashImagesApproval()
        }
        .disabled(!model.hasDiscardedImages)
        }
    }
}
