import SwiftUI

struct NativeVMConsolePanel: View {
    @EnvironmentObject private var model: DesktopAgentModel
    @Environment(\.desktopTheme) private var theme
    @StateObject private var session: NativeVMConsoleSession
    @Environment(\.locale) private var locale
    @State private var showingHelp = false
    @State private var reviewConsole = false
    private let vmName: String
    private let provisioningFlow: Bool

    init(vmName: String, apiBaseURL: String, userID: String, token: String, isImpersonating: Bool, provisioningFlow: Bool) {
        self.vmName = vmName
        self.provisioningFlow = provisioningFlow
        _session = StateObject(wrappedValue: NativeVMConsoleSession(
            apiBaseURL: apiBaseURL,
            vmName: vmName,
            userID: userID,
            token: token,
            isImpersonating: isImpersonating,
            provisioningFlow: provisioningFlow,
            organizationID: ""
        ))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if provisioningFlow {
                NativeGroupPanel(title: "VM boot output", subtitle: session.bootLog.status) {
                    ScrollView {
                        (session.bootLog.text.isEmpty ? Text(locale.desktopText("Boot output will appear here while the VM starts.")) : Text(session.bootLog.text))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(theme.text)
                            .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 180)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    if !vmName.isEmpty {
                        Text(verbatim: vmName).font(.headline).lineLimit(1)
                    }
                    Text(locale.desktopText(session.status)).font(.callout)
                        .foregroundStyle(session.isConnected ? theme.green : theme.textSecondary)
                    Spacer()
                    if canRequestConsole {
                        NativeVMSudoPasswordButton(vmName: vmName)
                        if !session.isConnected {
                            Button(locale.desktopText("Reconnect"), systemImage: "terminal") { reviewConsole = true }
                                .disabled(session.isPreparing)
                        } else {
                            Button("Ctrl-C") { session.sendControlC() }
                        }
                    }
                    Button(locale.desktopText("Back to VMs"), systemImage: "server.rack") {
                        model.openNativeDashboard(path: "/vms", label: "VMs")
                    }
                    .labelStyle(.iconOnly)
                    .help(locale.desktopText("Back to VMs"))
                    Button(locale.desktopText("Help"), systemImage: "info.circle") { showingHelp.toggle() }
                        .labelStyle(.iconOnly)
                        .help(locale.desktopText("Help"))
                        .popover(isPresented: $showingHelp) {
                            Text(locale.desktopText("Click terminal to type · Paste button for clipboard"))
                                .padding().frame(width: 280)
                        }
                }
                .controlSize(.small)
                NativeVMTerminalView(rows: session.terminal.historyRows, isConnected: session.isConnected, generation: session.generation,
                    cursorRow: session.terminal.cursorHistoryRow, cursorColumn: session.terminal.cursorColumnPosition,
                    cursorVisible: session.terminal.cursorVisible, cursorBlink: session.terminal.cursorBlink,
                    cursorStyle: session.terminal.cursorStyle, applicationCursorKeys: session.terminal.applicationCursorKeys,
                    bracketedPaste: session.terminal.bracketedPaste, mouseTracking: session.terminal.mouseTracking,
                    mouseTrackingMode: session.terminal.mouseTrackingMode, mouseEncoding: session.terminal.mouseEncoding,
                    alternateScreen: session.terminal.isAlternateScreen,
                    columns: session.terminal.columns, screenRows: session.terminal.rows,
                    onInput: session.sendInput,
                    onResize: session.resize)
                    .frame(minHeight: 280)
            }
        }
        .task(id: credentialScope) {
            session.updateCredentials(
                apiBaseURL: model.settings.apiBaseURL,
                userID: model.userIDForRequests,
                token: model.authTokenForRequests,
                isImpersonating: !model.settings.impersonationToken.isEmpty || !model.settings.impersonatingUserID.isEmpty,
                provisioningFlow: model.selectedNativeDashboardQuery["provisioning"] == "1",
                organizationID: model.selectedOrganizationID
            )
            reviewConsole = canRequestConsole
        }
        .confirmationDialog(
            "Open VM console?",
            isPresented: $reviewConsole,
            titleVisibility: .visible
        ) {
            Button("Open console") { startSession(reviewed: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This opens a server shell for \(vmName). If the VM is stopped, opening the console may start it.")
        }
        .onDisappear { session.disconnect() }
    }

    private var canRequestConsole: Bool {
        !model.userIDForRequests.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.authTokenForRequests.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && model.settings.impersonationToken.isEmpty && model.settings.impersonatingUserID.isEmpty
            && nativeVMConsoleWebSocketURL(apiBaseURL: model.settings.apiBaseURL, vmName: vmName) != nil
    }

    private var credentialScope: String {
        "\(model.settings.apiBaseURL)|\(model.userIDForRequests)|\(model.authTokenForRequests.hashValue)|\(model.settings.impersonationToken.hashValue)|\(model.settings.impersonatingUserID)|\(model.selectedOrganizationID)|\(model.selectedNativeDashboardQuery["provisioning"] ?? "")"
    }

    private func startSession(reviewed: Bool) {
        if session.isConnected || session.isPreparing { return }
        session.connect(reviewed: reviewed)
    }

}
