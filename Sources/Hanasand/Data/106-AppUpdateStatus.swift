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

enum AppUpdateStatus {
    case idle
    case checking(message: String)
    case downloading(message: String)
    case installing(message: String)
    case ready(message: String)
    case upToDate(message: String)
    case unavailable(message: String)
    case failed(message: String)

    var title: String {
        switch self {
        case .idle: return "Ready"
        case .checking: return "Checking"
        case .downloading: return "Downloading"
        case .installing: return "Installing"
        case .ready: return "Update staged"
        case .upToDate: return "Up to date"
        case .unavailable: return "No package"
        case .failed(let message): return message == "Server unavailable" ? "Server unavailable" : "Update failed"
        }
    }

    var message: String {
        switch self {
        case .idle: return "Idle"
        case .checking(let message), .downloading(let message), .installing(let message), .ready(let message), .upToDate(let message), .unavailable(let message), .failed(let message):
            return message
        }
    }

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    var isUpToDate: Bool {
        if case .upToDate = self { return true }
        return false
    }

    var isServerUnavailable: Bool {
        switch self {
        case .failed(let message):
            return message == "Server unavailable"
        default:
            return false
        }
    }

    var shouldShowUpdateAvailable: Bool {
        switch self {
        case .downloading, .installing, .ready, .unavailable:
            return true
        case .idle, .checking, .upToDate, .failed:
            return false
        }
    }

    func localizedTitle(language: DesktopLanguage) -> String {
        switch self {
        case .idle: return DesktopCopy.text("ready", language: language)
        case .checking: return DesktopCopy.text("checking", language: language)
        case .downloading: return DesktopCopy.text("downloading", language: language)
        case .installing: return DesktopCopy.text("installing", language: language)
        case .ready: return DesktopCopy.text("updateStaged", language: language)
        case .upToDate: return DesktopCopy.text("upToDate", language: language)
        case .unavailable: return DesktopCopy.text("noPackage", language: language)
        case .failed(let message): return language.locale.desktopText(message == "Server unavailable" ? message : "Update failed")
        }
    }

    func localizedMessage(language: DesktopLanguage) -> String {
        guard language != .english else { return message }
        switch self {
        case .idle:
            return DesktopCopy.text("idle", language: language)
        case .checking:
            return DesktopCopy.text("checking", language: language)
        case .downloading(let value):
            let version = value.replacingOccurrences(of: "Downloading ", with: "")
            return "\(DesktopCopy.text("downloading", language: language)) \(version)"
        case .installing(let value):
            let version = value.replacingOccurrences(of: "Installing ", with: "")
            return "\(DesktopCopy.text("installing", language: language)) \(version)"
        case .upToDate(let value):
            let version = value.replacingOccurrences(of: "Version ", with: "").trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return String(format: DesktopCopy.text("versionOnly", language: language), version)
        case .ready(let value):
            if let version = value.split(separator: " ").dropFirst().first, value.hasPrefix("Version ") {
                return String(format: DesktopCopy.text("relaunching", language: language), String(version))
            }
            return DesktopCopy.text("ready", language: language)
        case .unavailable(let value):
            if let version = value.range(of: #"Version ([0-9.]+)"#, options: .regularExpression) {
                let fragment = String(value[version]).replacingOccurrences(of: "Version ", with: "")
                return String(format: DesktopCopy.text("unavailableVersion", language: language), fragment)
            }
            return DesktopCopy.text("noPackage", language: language)
        case .failed(let value):
            return language.locale.desktopText(value == "Server unavailable" ? value : "Update failed")
        }
    }
}
