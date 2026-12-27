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

struct AISocketEvent: Decodable {
    let type: String
    let clients: [AIConnectedClient]?
    let client: AIConnectedClient?
    let conversationId: String?
    let title: String?
    let updatedAt: String?
    let archivedAt: String?
    let sidebarPinnedAt: String?
    let archived: Bool?
    let pinned: Bool?
    let requestId: String?
    let turnId: String?
    let assistantMessageId: String?
    let clientName: String?
    let delta: String?
    let content: String?
    let error: String?
    let toolId: String?
    let agentReply: String?
    let toolProgressLabel: String?
    let toolState: String?
    let toolTargets: [AISocketToolTarget]?
    let artifacts: [AIArtifact]?
    let overhead: AIOverheadSample?
    let userMessage: AISocketUserMessage?
    let messageId: String?
    let count: Int?
    let index: Int?
    let file: AISocketImageFile?
    let preview: String?
    let browser: AISocketBrowser?
}

struct AISocketBrowser: Decodable, Equatable {
    struct Cursor: Decodable, Equatable {
        let x: Int
        let y: Int
        let clicked: Bool
        let source: String
    }

    struct Frame: Decodable, Equatable {
        let encoding: String
        let image: String
        let width: Int
        let height: Int
    }

    let id: String
    let title: String
    let host: String
    let state: String
    var frame: Frame?
    let cursor: Cursor?
    var favicon: String?
}

struct AILiveBrowserPreview: Equatable {
    let conversationID: String
    let assistantMessageID: String
    let toolID: String
    let browser: AISocketBrowser
}

struct AISocketUserMessage: Decodable {
    let id: String
    let content: String
    let createdAt: String?
    let files: [AIChatAttachment]?
}

struct AISocketImageFile: Decodable {
    let id: String
    let name: String
    let type: String
}

struct AISocketToolTarget: Decodable {
    let id: String
    let name: String
    let type: String
    let state: String?
    let canManage: Bool?
}
