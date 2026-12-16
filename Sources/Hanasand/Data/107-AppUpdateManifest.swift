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

struct AppUpdateRelease: Decodable, Identifiable {
    let version: String
    let releasedAt: String
    let notes: String

    var id: String { version }

    var systemImage: String {
        let text = notes.lowercased()
        if text.containsAny(of: ["vm", "server", "infrastructure", "host", "console"]) { return "server.rack" }
        if text.containsAny(of: ["gallery", "image", "photo", "album"]) { return "photo.stack" }
        if text.containsAny(of: ["document", "pdf"]) { return "doc.text" }
        if text.containsAny(of: ["chat", "ai", "conversation", "model"]) { return "sparkles" }
        if text.containsAny(of: ["site", "responsive", "mobile", "styling", "layout"]) { return "rectangle.3.group" }
        if text.containsAny(of: ["account", "auth", "session", "sign-in"]) { return "person.crop.circle" }
        if text.containsAny(of: ["setting", "control", "endpoint", "remote-control"]) { return "slider.horizontal.3" }
        if text.containsAny(of: ["update", "release", "version", "notarization"]) { return "arrow.triangle.2.circlepath" }
        if text.containsAny(of: ["bug", "fix", "improv", "restore", "issue"]) { return "ladybug" }
        return "shippingbox"
    }

    func formattedReleaseDate(language: DesktopLanguage) -> String? {
        guard let date = Self.parseReleaseDate(releasedAt) else { return nil }
        let calendar = Calendar.current
        if calendar.isDateInYesterday(date) { return DesktopCopy.text("yesterday", language: language) }
        if calendar.isDateInToday(date) {
            if releasedAt.contains("T") {
                let relative = RelativeDateTimeFormatter()
                relative.locale = language.locale
                return relative.localizedString(for: date, relativeTo: .now)
            }
            return DesktopCopy.text("today", language: language)
        }

        let formatter = DateFormatter()
        formatter.locale = language.locale
        formatter.timeZone = .current
        formatter.dateFormat = calendar.isDate(date, equalTo: .now, toGranularity: .year) ? "dd.MM" : "dd.MM.yy"
        return formatter.string(from: date)
    }

    private static func parseReleaseDate(_ rawValue: String) -> Date? {
        let internet = ISO8601DateFormatter()
        internet.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = internet.date(from: rawValue) { return date }
        internet.formatOptions = [.withInternetDateTime]
        if let date = internet.date(from: rawValue) { return date }

        let dateOnly = DateFormatter()
        dateOnly.locale = Locale(identifier: "en_US_POSIX")
        dateOnly.timeZone = .current
        dateOnly.dateFormat = "yyyy-MM-dd"
        return dateOnly.date(from: rawValue)
    }

    enum CodingKeys: String, CodingKey {
        case version
        case releasedAt = "released_at"
        case notes
    }
}

private extension String {
    func containsAny(of values: [String]) -> Bool {
        values.contains { self.contains($0) }
    }
}

struct AppUpdateManifest: Decodable {
    let app: String
    let platform: String
    let installedVersion: String
    let latestVersion: String
    let updateAvailable: Bool
    let channel: String
    let releasedAt: String
    let notes: String
    let downloadURL: URL
    let packageSize: Int?
    let sha256: String?

    enum CodingKeys: String, CodingKey {
        case app
        case platform
        case installedVersion = "installed_version"
        case latestVersion = "latest_version"
        case updateAvailable = "update_available"
        case channel
        case releasedAt = "released_at"
        case notes
        case downloadURL = "download_url"
        case packageSize = "package_size"
        case sha256
    }

    func hasNewerVersion(than currentVersion: String) -> Bool {
        let latestParts = latestVersion.semanticVersionParts
        let currentParts = currentVersion.semanticVersionParts
        let count = max(latestParts.count, currentParts.count)

        for index in 0..<count {
            let latestValue = index < latestParts.count ? latestParts[index] : 0
            let currentValue = index < currentParts.count ? currentParts[index] : 0
            if latestValue != currentValue {
                return latestValue > currentValue
            }
        }

        return false
    }
}
