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

struct DesktopShell: View {
    @EnvironmentObject var model: DesktopAgentModel
    @Environment(\.colorScheme) var colorScheme
    @AppStorage("hanasand.desktop.sidebarWidth") var sidebarWidth = 260.0
    @FocusState var commandFocused: Bool

    var body: some View {
        let theme = DesktopTheme(preference: model.appearancePreference, systemScheme: colorScheme)

        Group {
            if let accountPath = model.selectedDashboardPath,
               NativeAccountRoutePanel.supports(path: accountPath) {
                NativeAccountRoutePanel(path: accountPath, query: model.selectedNativeDashboardQuery)
            } else if model.hasHanasandAuth {
                HStack(spacing: 0) {
                    Sidebar()
                        .frame(width: model.sidebarVisible ? sidebarWidth : 68)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    if model.sidebarVisible {
                        SidebarResizeHandle(width: $sidebarWidth)
                    }
                    MainWorkspace(commandFocused: $commandFocused)
                }
            } else {
                HanasandLoginGate()
            }
        }
        .background(theme.background)
        .tint(theme.accent)
        .foregroundStyle(theme.text)
        .environment(\.desktopTheme, theme)
        .preferredColorScheme(model.appearancePreference.preferredColorScheme)
        .background(WindowFrameRestorer(storageKey: "hanasand.desktop.windowFrame"))
        .onChange(of: model.focusCommand) {
            commandFocused = true
        }
        .overlay {
            if model.routeSearchPresented {
                DesktopRouteSearchPalette(isPresented: $model.routeSearchPresented)
                    .environmentObject(model)
                    .environment(\.desktopTheme, theme)
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        .environment(\.locale, model.selectedLanguage.locale)
    }
}
