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
    @CommandsBuilder var agentCommands: some Commands {
        CommandMenu(model.selectedLanguage.locale.desktopText("Agent")) {
        Button(model.selectedLanguage.locale.desktopText("Run Status")) {
        model.runStatusCommand()
        }
        .keyboardShortcut("r", modifiers: [.command, .control])

        Button(model.selectedLanguage.locale.desktopText("Search or Ask Hanasand AI")) {
            model.routeSearchPresented = true
        }
        .keyboardShortcut("k", modifiers: [.command])
        
        Button(model.selectedLanguage.locale.desktopText("Focus Chat")) { model.focusCommand.toggle() }
            .keyboardShortcut("k", modifiers: [.command, .shift])
        }
    }
}
