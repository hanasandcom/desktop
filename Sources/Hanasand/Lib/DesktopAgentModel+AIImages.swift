import AppKit
import Foundation
import ImageIO
import OSLog
import UniformTypeIdentifiers

extension DesktopAgentModel {
    func chooseAIChatImages() {
        guard settings.impersonationToken.isEmpty, settings.impersonatingUserID.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Attach Images"
        guard panel.runModal() == .OK else { return }
        addAIChatImages(panel.urls)
    }

    func addAIChatImages(_ urls: [URL]) {
        var drafts = aiPromptImages
        var totalBytes = drafts.reduce(0) { total, item in
            total + ((try? item.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        for url in urls where drafts.count < 25 {
            guard url.isFileURL,
                  let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image),
                  let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size > 0, size <= 20 * 1024 * 1024, totalBytes + size <= 20 * 1024 * 1024 else { continue }
            drafts.append(AIChatImageDraft(
                id: UUID().uuidString.lowercased(),
                url: url,
                name: String(url.lastPathComponent.prefix(240)),
                type: type.preferredMIMEType ?? "image/jpeg"
            ))
            totalBytes += size
        }
        aiPromptImages = drafts
    }

    func removeAIChatImage(_ draft: AIChatImageDraft) {
        aiPromptImages.removeAll { $0.id == draft.id }
    }

    func clearAIImageSlot(messageID: String, conversationID: String) {
        guard let timestamp = aiImageSlotCreatedAt[messageID], Date().timeIntervalSince(timestamp) >= 120 else { return }
        aiImageSlotCreatedAt.removeValue(forKey: messageID)
        aiImagePreviews.removeValue(forKey: messageID)
        guard let index = aiMessages.firstIndex(where: { $0.id == messageID && $0.role == .user }) else { return }
        aiMessages[index].attachments.removeAll(where: \.isPending)
        if aiMessages[index].content.isEmpty && aiMessages[index].attachments.isEmpty {
            aiMessages.remove(at: index)
        }
    }

    func sendAIImageSlotNotice(conversationID: String, messageID: String, count: Int) async {
        guard (0...25).contains(count), !conversationID.isEmpty, !messageID.isEmpty,
              let socket = aiSocketTask, aiSocketConnected else { return }
        let payload: [String: Any] = [
            "type": "image_slots",
            "conversationId": conversationID,
            "messageId": messageID,
            "count": count,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        try? await socket.send(.string(text))
    }

    func sendAIImageReadyNotice(conversationID: String, messageID: String, index: Int, attachment: AIChatAttachment) async {
        guard (0..<25).contains(index), !conversationID.isEmpty, !messageID.isEmpty,
              attachment.id.utf8.count <= 160, attachment.name.utf8.count <= 240,
              attachment.type.lowercased().hasPrefix("image/"),
              let socket = aiSocketTask, aiSocketConnected else { return }
        let payload: [String: Any] = [
            "type": "image_ready",
            "conversationId": conversationID,
            "messageId": messageID,
            "index": index,
            "file": ["id": attachment.id, "name": attachment.name, "type": attachment.type],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        try? await socket.send(.string(text))
    }

    func sendAIImagePreviewNotice(conversationID: String, messageID: String, index: Int, preview: String) async {
        guard (0..<25).contains(index), !conversationID.isEmpty, !messageID.isEmpty,
              preview.utf8.count <= 12_288, preview.hasPrefix("data:image/jpeg;base64,"),
              let socket = aiSocketTask, aiSocketConnected else { return }
        let payload: [String: Any] = [
            "type": "image_preview",
            "conversationId": conversationID,
            "messageId": messageID,
            "index": index,
            "preview": preview,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        try? await socket.send(.string(text))
    }
}

enum NativeAIChatImageEncoder {
    static func encode(_ url: URL) throws -> Data {
        try render(url, maxPixelSize: 2048, quality: 0.82, maxBytes: 4 * 1024 * 1024)
    }

    static func encodePreview(_ url: URL) throws -> String {
        for dimension in [256, 192, 128, 96] {
            for quality in [0.35, 0.25, 0.16, 0.1] {
                let data = try render(url, maxPixelSize: dimension, quality: quality, maxBytes: 8_192)
                let value = "data:image/jpeg;base64,\(data.base64EncodedString())"
                if value.utf8.count <= 12_288 { return value }
            }
        }
        throw NativePublicMediaImportError.tooLarge
    }

    private static func render(_ url: URL, maxPixelSize: Int, quality: Double, maxBytes: Int) throws -> Data {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let fileData = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !fileData.isEmpty, fileData.count <= 20 * 1024 * 1024 else {
            throw NativePublicMediaImportError.tooLarge
        }
        guard let source = CGImageSourceCreateWithData(fileData as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
              ] as CFDictionary) else {
            throw NativePublicMediaImportError.unsupportedMediaType
        }
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality]),
              !data.isEmpty, data.count <= maxBytes else {
            throw NativePublicMediaImportError.tooLarge
        }
        return data
    }
}
