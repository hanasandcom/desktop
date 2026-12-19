import AppKit
import Foundation

struct AIHostPowerImpactEnvelope: Decodable {
    let host: String
    let displayName: String?
    let hostStatus: String
    let runningServiceCount: Int
    let runningVmCount: Int
    let unverifiedVmCount: Int
}

private struct AIHostPowerReceipt: Decodable {
    let status: String
    let host: String
    let action: String
    let requestedAt: String
}

private struct AIHostPowerBody: Encodable {
    let action: String
    let runningServiceCount: Int
    let runningVmCount: Int
    let unverifiedVmCount: Int
    var confirmation: String?
    var confirmedImpact: Bool?
}

extension DesktopAgentModel {
    func requestAIHostPower(hostID: String, displayName: String, action: String) async throws -> String {
        guard ["inspur", "ovh"].contains(hostID), ["poweroff", "reboot"].contains(action),
              settings.impersonationToken.isEmpty, settings.impersonatingUserID.isEmpty,
              !settings.authToken.isEmpty, !settings.userID.isEmpty else {
            throw AIHostPowerError.notAuthorized
        }
        let scope = infrastructureIdentity
        let hostURL = settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("host-overview/\(hostID)")
        let impact: AIHostPowerImpactEnvelope = try await requestJSON(hostURL, authenticated: true)
        guard impact.host == hostID, impact.hostStatus == "online",
              impact.runningServiceCount >= 0, impact.runningVmCount >= 0,
              impact.unverifiedVmCount == 0,
              let verifiedName = impact.displayName, !verifiedName.isEmpty else {
            throw AIHostPowerError.impactUnavailable
        }
        let verifiedDisplayName = verifiedName

        var confirmation: String?
        var confirmedImpact: Bool?
        if impact.runningServiceCount > 0 || impact.runningVmCount > 0 {
            guard confirmHostName(verifiedDisplayName, action: action, impact: impact) else {
                throw AIHostPowerError.cancelled
            }
            guard confirmProductionImpact(displayName: verifiedDisplayName, action: action, impact: impact) else {
                throw AIHostPowerError.cancelled
            }
            confirmation = verifiedDisplayName
            confirmedImpact = true
        }

        let body = AIHostPowerBody(
            action: action,
            runningServiceCount: impact.runningServiceCount,
            runningVmCount: impact.runningVmCount,
            unverifiedVmCount: impact.unverifiedVmCount,
            confirmation: confirmation,
            confirmedImpact: confirmedImpact
        )
        guard scope == infrastructureIdentity, !Task.isCancelled else { throw AIHostPowerError.cancelled }
        let payload = try JSONEncoder().encode(body)
        let powerURL = settings.apiBaseURL.normalizedBaseURL.appendingAPIPath("host-overview/\(hostID)/power")
        let receipt: AIHostPowerReceipt = try await requestJSON(powerURL, method: "POST", body: payload, authenticated: true)
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard receipt.status == "requested", receipt.host == hostID, receipt.action == action,
              (fractional.date(from: receipt.requestedAt) ?? ISO8601DateFormatter().date(from: receipt.requestedAt)) != nil else {
            throw AIHostPowerError.requestNotConfirmed
        }
        return "\(action == "reboot" ? "Restart" : "Power off") requested for \(verifiedDisplayName)."
    }

    private func confirmHostName(_ hostName: String, action: String, impact: AIHostPowerImpactEnvelope) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Confirm action for \(hostName)"
        alert.informativeText = "Type the exact host name below. This affects \(impact.runningServiceCount) running services and \(impact.runningVmCount) running VMs."
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 250, height: 24))
        input.placeholderString = hostName
        alert.accessoryView = input
        return alert.runModal() == .alertFirstButtonReturn && input.stringValue == hostName
    }

    private func confirmProductionImpact(displayName: String, action: String, impact: AIHostPowerImpactEnvelope) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Confirm production impact"
        alert.informativeText = "This will \(action == "reboot" ? "reboot" : "power off") \(displayName), interrupting \(impact.runningServiceCount) services and \(impact.runningVmCount) running VMs. Continue?"
        alert.addButton(withTitle: action == "reboot" ? "Reboot host" : "Power off host")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
}

private enum AIHostPowerError: LocalizedError {
    case notAuthorized
    case impactUnavailable
    case cancelled
    case requestNotConfirmed

    var errorDescription: String? {
        switch self {
        case .notAuthorized: "Sign in to your own account before managing hosts."
        case .impactUnavailable: "Could not verify the host is online and all VM workloads. No action was sent."
        case .cancelled: "Host action cancelled."
        case .requestNotConfirmed: "The host action response could not be verified. Refresh host status before trying again."
        }
    }
}
