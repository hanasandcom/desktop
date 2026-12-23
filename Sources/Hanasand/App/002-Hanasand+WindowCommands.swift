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
    @CommandsBuilder var windowCommands: some Commands {
        CommandGroup(after: .toolbar) {
        Button(model.selectedLanguage.locale.desktopText("Focus Control")) {
        model.selectedSection = .control
        model.focusCommand.toggle()
        }
        .keyboardShortcut("k", modifiers: [.command, .option])
        
        Button(model.selectedLanguage.locale.desktopText("Zoom Window")) {
        model.zoomWindow()
        }
        .keyboardShortcut("=", modifiers: [.command, .option])
        
        Button(model.selectedLanguage.locale.desktopText("Minimize Window")) {
        model.minimizeWindow()
        }
        .keyboardShortcut("m", modifiers: [.command])
        
        Button(model.selectedLanguage.locale.desktopText("Toggle Full Screen")) {
        model.toggleFullScreen()
        }
        .keyboardShortcut("f", modifiers: [.command, .control])
        
        Divider()
        
        Button(model.selectedLanguage.locale.desktopText("Reset Native Layout")) {
        model.resetNativeLayout()
        }
        .keyboardShortcut("0", modifiers: [.command, .option])
        }
    }
}
