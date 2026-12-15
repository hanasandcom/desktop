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
    @CommandsBuilder var appCommands: some Commands {
        sidebarCommands
        windowCommands
        fileCommands
        controlCommands
        navigateCommands
        agentCommands
        mailCommands
        documentCommands
        imageCommands
        CommandGroup(after: .appInfo) {
            Button("Search Routes…") { model.routeSearchPresented = true }
                .keyboardShortcut("k", modifiers: .command)
        }
    }
}
