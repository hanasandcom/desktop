import AppKit
import SwiftUI

struct HostConsoleView: View {
    @Environment(\.desktopTheme) private var theme
    @State private var selectedHost: HostOverviewEnvelope.Host

    private let hosts: [HostOverviewEnvelope.Host]
    private let apiBaseURL: String
    private let userID: String
    private let token: String
    private let isImpersonating: Bool
    private let onBack: () -> Void

    init(host: HostOverviewEnvelope.Host, hosts: [HostOverviewEnvelope.Host], apiBaseURL: String, userID: String, token: String, isImpersonating: Bool, onBack: @escaping () -> Void) {
        _selectedHost = State(initialValue: host)
        self.hosts = hosts
        self.apiBaseURL = apiBaseURL
        self.userID = userID
        self.token = token
        self.isImpersonating = isImpersonating
        self.onBack = onBack
    }

    var body: some View {
        HostConsoleHostView(host: selectedHost, hosts: hosts, apiBaseURL: apiBaseURL, userID: userID, token: token,
                            isImpersonating: isImpersonating, onSelectHost: { selectedHost = $0 }, onBack: onBack)
            .id(selectedHost.id.rawValue)
            .padding(.top, 8)
            .frame(maxWidth: .infinity, minHeight: 440, maxHeight: .infinity)
            .preferredColorScheme(.dark)
    }
}

private struct HostConsoleHostView: View {
    @Environment(\.desktopTheme) private var theme
    @StateObject private var session: HostConsoleSession
    let host: HostOverviewEnvelope.Host
    let hosts: [HostOverviewEnvelope.Host]
    let onSelectHost: (HostOverviewEnvelope.Host) -> Void
    let onBack: () -> Void

    init(host: HostOverviewEnvelope.Host, hosts: [HostOverviewEnvelope.Host], apiBaseURL: String, userID: String, token: String, isImpersonating: Bool,
         onSelectHost: @escaping (HostOverviewEnvelope.Host) -> Void, onBack: @escaping () -> Void) {
        self.host = host
        self.hosts = hosts
        self.onSelectHost = onSelectHost
        self.onBack = onBack
        _session = StateObject(wrappedValue: HostConsoleSession(host: host.id, apiBaseURL: apiBaseURL, userID: userID, token: token, isImpersonating: isImpersonating))
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(host.name) console").font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.text)
                    Text(LocalizedStringKey(session.status)).font(.system(size: 13)).foregroundStyle(session.isConnected ? theme.textSecondary : theme.danger)
                        .lineLimit(1).textSelection(.enabled)
                }
                Spacer(minLength: 12)
                if hosts.count > 1 {
                    Menu {
                        ForEach(hosts) { option in Button(option.name) { onSelectHost(option) } }
                    } label: { Label(host.name, systemImage: "chevron.down").padding(.horizontal, 12).padding(.vertical, 8).background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous)) }
                    .menuStyle(.borderlessButton).fixedSize().buttonStyle(.plain)
                }
                Button { NSApp.keyWindow?.toggleFullScreen(nil) } label: { consoleToolbarIcon("arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(.plain)
                    .help("Toggle full screen")

                Button(action: onBack) { consoleToolbarIcon("arrow.left") }
                    .buttonStyle(.plain)
                    .help("Back to hosts")
                Button { session.disconnect(); session.connect() } label: {
                    Label("Reconnect", systemImage: "arrow.clockwise")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(theme.divider, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Reconnect console")
            }

            NativeVMTerminalView(rows: session.terminal.historyRows, isConnected: session.isConnected, generation: session.generation,
                cursorRow: session.terminal.cursorHistoryRow, cursorColumn: session.terminal.cursorColumnPosition,
                cursorVisible: session.terminal.cursorVisible, cursorBlink: session.terminal.cursorBlink,
                cursorStyle: session.terminal.cursorStyle, applicationCursorKeys: session.terminal.applicationCursorKeys,
                bracketedPaste: session.terminal.bracketedPaste, mouseTracking: session.terminal.mouseTracking,
                mouseTrackingMode: session.terminal.mouseTrackingMode, mouseEncoding: session.terminal.mouseEncoding,
                alternateScreen: session.terminal.isAlternateScreen,
                columns: session.terminal.columns, screenRows: session.terminal.rows,
                onInput: session.sendInput, onResize: session.resize)
                .environment(\.nativeTerminalCompactChrome, true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { session.connect() }
        .onDisappear { session.disconnect() }
    }

    private func consoleToolbarIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(theme.text)
            .frame(width: 38, height: 36)
            .background(theme.cardRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(theme.divider, lineWidth: 1))
    }
}
