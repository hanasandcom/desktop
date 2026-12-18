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
    let requestId: String?
    let turnId: String?
    let assistantMessageId: String?
    let clientName: String?
    let delta: String?
    let content: String?
    let error: String?
    let toolId: String?
    let toolProgressLabel: String?
    let toolState: String?
    let toolTargets: [AISocketToolTarget]?
    let artifacts: [AIArtifact]?
    let overhead: AIOverheadSample?
    let userMessage: AISocketUserMessage?
}

struct AISocketUserMessage: Decodable {
    let id: String
    let content: String
    let createdAt: String?
    let files: [AIChatAttachment]?
}

struct AISocketToolTarget: Decodable {
    let id: String
    let name: String
    let type: String
    let state: String?
    let canManage: Bool?
}
