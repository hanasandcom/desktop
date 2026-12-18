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

struct AIArtifact: Decodable, Equatable {
    let kind: String?
    let title: String?
    let label: String?
    let path: String?
    let url: String?
    let content: String?
    let summary: String?
    let data: [String: DesktopAIJSONValue]?

    var displayTitle: String {
        title ?? label ?? path ?? "Artifact"
    }

    var displayDetail: String {
        summary ?? path ?? content?.prefix(220).description ?? "File artifact produced by the model."
    }
}
