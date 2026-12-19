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

struct AIPromptRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: DesktopAIJSONValue
    }

    struct UserMessage: Encodable {
        let id: String
        let content: String
        let createdAt: String
        let files: [File]
    }

    struct File: Encodable {
        let id: String
        let name: String
        let type: String
    }

    let type: String
    let conversationId: String
    let assistantMessageId: String
    let userMessage: UserMessage
    let clientName: String
    let messages: [Message]
    let maxTokens: Int
    let temperature: Double
}
