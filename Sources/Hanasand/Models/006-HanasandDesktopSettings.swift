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

struct HanasandDesktopSettings: Codable, Equatable {
    var websiteBaseURL = "https://hanasand.com"
    var apiBaseURL = "https://api.hanasand.com/api"
    var internalAPIBaseURL = "https://internal.hanasand.com/api"
    var cdnBaseURL = "https://cdn.hanasand.com/api"
    var authToken = ""
    var languageCode = DesktopLanguage.english.rawValue
    var userID = ""
    var impersonationToken = ""
    var impersonatingUserID = ""
    var impersonatingUserName = ""
    var selectedOrganizationID = ""
    var selectedOrganizationUserID = ""
    var selectedWorkspacePreferenceIsExplicit = false
    var codexAPIPath = "/tools/ai"
    var aiAPIURL = "https://api.hanasand.com/api/tools/ai"
    var desktopAgentBaseURL = "https://localhost:45731"
    var vpnURLScheme = "ciscoanyconnect://"
    var serverBaseURL = ""
    var serverStartPath = "/start"
    var serverStopPath = "/stop"
    var serverLogsPath = "/logs"

    enum CodingKeys: String, CodingKey {
        case websiteBaseURL
        case apiBaseURL
        case internalAPIBaseURL
        case cdnBaseURL
        case authToken
        case languageCode
        case userID
        case impersonationToken
        case impersonatingUserID
        case impersonatingUserName
        case selectedOrganizationID
        case selectedOrganizationUserID
        case selectedWorkspacePreferenceIsExplicit
        case codexAPIPath
        case aiAPIURL
        case desktopAgentBaseURL
        case vpnURLScheme
        case serverBaseURL
        case serverStartPath
        case serverStopPath
        case serverLogsPath
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        websiteBaseURL = try container.decodeIfPresent(String.self, forKey: .websiteBaseURL) ?? websiteBaseURL
        apiBaseURL = try container.decodeIfPresent(String.self, forKey: .apiBaseURL) ?? apiBaseURL
        internalAPIBaseURL = try container.decodeIfPresent(String.self, forKey: .internalAPIBaseURL) ?? internalAPIBaseURL
        cdnBaseURL = try container.decodeIfPresent(String.self, forKey: .cdnBaseURL) ?? cdnBaseURL
        authToken = try container.decodeIfPresent(String.self, forKey: .authToken) ?? authToken
        languageCode = try container.decodeIfPresent(String.self, forKey: .languageCode) ?? languageCode
        userID = try container.decodeIfPresent(String.self, forKey: .userID) ?? userID
        impersonationToken = try container.decodeIfPresent(String.self, forKey: .impersonationToken) ?? impersonationToken
        impersonatingUserID = try container.decodeIfPresent(String.self, forKey: .impersonatingUserID) ?? impersonatingUserID
        impersonatingUserName = try container.decodeIfPresent(String.self, forKey: .impersonatingUserName) ?? impersonatingUserName
        selectedOrganizationID = try container.decodeIfPresent(String.self, forKey: .selectedOrganizationID) ?? selectedOrganizationID
        selectedOrganizationUserID = try container.decodeIfPresent(String.self, forKey: .selectedOrganizationUserID) ?? selectedOrganizationUserID
        selectedWorkspacePreferenceIsExplicit = try container.decodeIfPresent(Bool.self, forKey: .selectedWorkspacePreferenceIsExplicit) ?? false
        codexAPIPath = try container.decodeIfPresent(String.self, forKey: .codexAPIPath) ?? codexAPIPath
        aiAPIURL = try container.decodeIfPresent(String.self, forKey: .aiAPIURL) ?? aiAPIURL
        let savedDesktopAgentBaseURL = try container.decodeIfPresent(String.self, forKey: .desktopAgentBaseURL)
        if savedDesktopAgentBaseURL == "http://localhost:45731" {
            desktopAgentBaseURL = "https://localhost:45731"
        } else if savedDesktopAgentBaseURL == "http://127.0.0.1:45731" {
            desktopAgentBaseURL = "https://127.0.0.1:45731"
        } else {
            desktopAgentBaseURL = savedDesktopAgentBaseURL ?? desktopAgentBaseURL
        }
        vpnURLScheme = try container.decodeIfPresent(String.self, forKey: .vpnURLScheme) ?? vpnURLScheme
        serverBaseURL = try container.decodeIfPresent(String.self, forKey: .serverBaseURL) ?? serverBaseURL
        serverStartPath = try container.decodeIfPresent(String.self, forKey: .serverStartPath) ?? serverStartPath
        serverStopPath = try container.decodeIfPresent(String.self, forKey: .serverStopPath) ?? serverStopPath
        serverLogsPath = try container.decodeIfPresent(String.self, forKey: .serverLogsPath) ?? serverLogsPath
    }
}
