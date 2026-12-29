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

struct AIChatMessage: Identifiable, Equatable {
    enum Role: String {
        case user
        case assistant
    }

    let id: String
    let role: Role
    var content: String
    var createdAt: Date
    var isPending: Bool
    var isError: Bool
    var isReconnectNotice: Bool
    var reconnectStartedAt: Date?
    var reconnectedAt: Date?
    var toolProgressLabel: String?
    var toolActivities: [AIToolActivity]
    var attachments: [AIChatAttachment]
    var artifacts: [AIArtifact]

    init(
        id: String = UUID().uuidString,
        role: Role,
        content: String,
        createdAt: Date = Date(),
        isPending: Bool = false,
        isError: Bool = false,
        isReconnectNotice: Bool = false,
        reconnectStartedAt: Date? = nil,
        reconnectedAt: Date? = nil,
        toolProgressLabel: String? = nil,
        toolActivities: [AIToolActivity] = [],
        attachments: [AIChatAttachment] = [],
        artifacts: [AIArtifact] = []
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.createdAt = createdAt
        self.isPending = isPending
        self.isError = isError
        self.isReconnectNotice = isReconnectNotice
        self.reconnectStartedAt = reconnectStartedAt
        self.reconnectedAt = reconnectedAt
        self.toolProgressLabel = toolProgressLabel
        self.toolActivities = toolActivities
        self.attachments = attachments
        self.artifacts = artifacts
    }

    static let seed = [
        AIChatMessage(role: .assistant, content: "Ask a question and I will route it to the fastest connected Hanasand model. Tool use, timing, and file artifacts will appear in the run trace.")
    ]
}

struct AIChatAttachment: Identifiable, Equatable, Decodable, Sendable {
    let id: String
    let name: String
    let type: String
    var isPending: Bool
    var localURL: URL?

    init(id: String, name: String, type: String, isPending: Bool = false, localURL: URL? = nil) {
        self.id = id
        self.name = name
        self.type = type
        self.isPending = isPending
        self.localURL = localURL
    }

    private enum CodingKeys: String, CodingKey { case id, name, type }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        type = try values.decode(String.self, forKey: .type)
        isPending = false
        localURL = nil
    }
}

struct AIChatImageDraft: Identifiable, Equatable, Sendable, Codable {
    let id: String
    let url: URL
    let name: String
    let type: String
}

struct AIToolActivityTarget: Identifiable, Equatable {
    let id: String
    let name: String
    let type: String
    var state: String?
    var canManage: Bool?
}

struct AIToolActivity: Identifiable, Equatable {
    let id: String
    var label: String
    var state: String
    var targets: [AIToolActivityTarget]
    var reply: String? = nil
}
