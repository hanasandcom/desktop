import CryptoKit
import Foundation
import Observation

struct DesktopDraftFile: Codable, Equatable {
    let id, name, type: String
    let parts: Int

    var json: DesktopAIJSONValue {
        .object(["id": .string(id), "name": .string(name), "type": .string(type), "parts": .number(Double(parts))])
    }

    func query(_ part: Int) -> [URLQueryItem] {
        [.init(name: "file", value: id), .init(name: "part", value: String(part))]
    }
}

private struct DraftResponse: Decodable {
    struct Body: Decodable {
        let text: String
        let files: [DesktopDraftFile]
    }
    let revision: String
    let body: Body?
}

private struct DraftPart: Decodable { let data: String }
private struct DraftReceipt: Decodable { let ok: Bool }

extension DesktopAIWorkspaceClient {
    // Keep the wire format identical to web and mobile. 288 KiB expands to 393216 base64 characters.
    private static let chunk = 288 * 1024

    func uploadDraftFile(_ file: AIChatImageDraft, chat: String, id: String) async throws -> DesktopDraftFile {
        let scoped = file.url.startAccessingSecurityScopedResource()
        defer { if scoped { file.url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: file.url)
        defer { try? handle.close() }
        let bytes = try handle.seekToEnd()
        guard bytes <= 512 * Self.chunk else { throw ClientError.invalidResponse }
        try handle.seek(toOffset: 0)
        let ref = DesktopDraftFile(id: id, name: file.name, type: file.type,
                                   parts: max(1, (Int(bytes) + Self.chunk - 1) / Self.chunk))
        for part in 0..<ref.parts {
            try Task.checkCancellation()
            let data = try handle.read(upToCount: Self.chunk) ?? Data()
            guard data.count == min(Self.chunk, Int(bytes) - part * Self.chunk) else { throw ClientError.invalidResponse }
            let receipt: DraftReceipt = try await draftRequest(chat, query: ref.query(part),
                                                               body: ["data": .string(data.base64EncodedString())])
            guard receipt.ok else { throw ClientError.invalidResponse }
        }
        return ref
    }

    func downloadDraftFile(_ ref: DesktopDraftFile, chat: String, directory: URL) async throws -> AIChatImageDraft {
        guard (1...512).contains(ref.parts) else { throw ClientError.invalidResponse }
        // Never use a remote file name or identifier as a filesystem path.
        let target = directory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        guard FileManager.default.createFile(atPath: target.path, contents: nil, attributes: [.posixPermissions: 0o600])
        else { throw ClientError.invalidResponse }
        do {
            let handle = try FileHandle(forWritingTo: target)
            defer { try? handle.close() }
            for part in 0..<ref.parts {
                try Task.checkCancellation()
                let response: DraftPart = try await draftRequest(chat, query: ref.query(part))
                guard response.data.utf8.count <= 393216, let data = Data(base64Encoded: response.data) else {
                    throw ClientError.invalidResponse
                }
                try handle.write(contentsOf: data)
            }
            return AIChatImageDraft(id: ref.id, url: target, name: ref.name, type: ref.type)
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }
}

@MainActor @Observable
final class DesktopChatDraft {
    private struct Snapshot: Codable {
        var base = ""
        var revision = ""
        var text = ""
        var files: [AIChatImageDraft] = []
        var refs: [String: DesktopDraftFile] = [:]
        var dirty: Bool { revision != base }
    }

    private let chat: String
    private let client: DesktopAIWorkspaceClient?
    private let directory: URL
    private let journal: URL
    private var value = Snapshot()
    private var conflict: String?
    private var busy = false
    @ObservationIgnored private var pending: Task<Void, Never>?
    private(set) var warning = ""
    var text: String {
        get { value.text }
        set {
            guard newValue != value.text else { return }
            value.text = newValue
            edited()
        }
    }
    var files: [AIChatImageDraft] {
        get { value.files }
        set {
            guard newValue != value.files else { return }
            value.files = newValue
            value.refs = value.refs.filter { key, _ in newValue.contains { $0.id == key } }
            edited()
        }
    }

    init(chat: String = "new", client: DesktopAIWorkspaceClient? = nil, directory: URL = .temporaryDirectory) {
        self.chat = chat
        self.client = client
        self.directory = directory
        journal = directory.appendingPathComponent("pending.json")
        if client != nil, let data = try? Data(contentsOf: journal), let saved = try? JSONDecoder().decode(Snapshot.self, from: data) {
            value = saved
        }
    }

    static func scope(settings: HanasandDesktopSettings, conversation: String?) -> String {
        let key = [settings.apiBaseURL, settings.userID, conversation ?? "new"].joined(separator: "\u{0}")
        return SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    convenience init(settings: HanasandDesktopSettings, conversation: String?) {
        let scope = Self.scope(settings: settings, conversation: conversation)
        self.init(chat: conversation ?? "new", client: try? DesktopAIWorkspaceClient(settings: settings),
                  directory: URL.applicationSupportDirectory.appendingPathComponent("Hanasand/ChatDrafts/" + scope))
    }

    private func persist() {
        do {
            if value.dirty {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                try JSONEncoder().encode(value).write(to: journal, options: .atomic)
            } else if FileManager.default.fileExists(atPath: journal.path) {
                try FileManager.default.removeItem(at: journal)
            }
        } catch {
            warning = "Couldn’t save this draft locally. Keep this window open."
        }
    }

    private func edited() {
        guard client != nil else { return }
        if let conflict {
            value.base = conflict
            // A different device may have removed the older file parts.
            value.refs.removeAll()
            self.conflict = nil
        }
        value.revision = UUID().uuidString
        warning = ""
        persist()
        pending?.cancel()
        // Retain this session until the final edit has been flushed, even on a chat switch.
        pending = Task {
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            pending = nil
            await sync()
        }
    }

    func watch() async {
        guard client != nil else { return }
        while !Task.isCancelled {
            await Task { await sync() }.value
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
        }
    }

    func sync() async {
        guard let client, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            while true {
                let start = value
                let remote: DraftResponse = try await client.draftRequest(chat, query: [.init(name: "since", value: start.base)])
                guard value.revision == start.revision else { continue }
                if start.dirty {
                    guard start.text.utf16.count <= 200_000, start.files.count <= 100 else {
                        warning = "Reduce the draft to 200,000 characters and 100 attachments to sync."
                        return
                    }
                    if remote.revision != start.revision {
                        guard remote.revision == start.base else {
                            conflict = remote.revision
                            warning = "Draft changed on another device. Edit again to replace that draft with yours."
                            return
                        }
                        var refs: [DesktopDraftFile] = []
                        for (index, file) in start.files.enumerated() {
                            if let existing = value.refs[file.id] {
                                refs.append(existing)
                            } else {
                                let ref = try await client.uploadDraftFile(file, chat: chat, id: start.revision + "-\(index)")
                                if value.files.contains(file) { value.refs[file.id] = ref }
                                refs.append(ref)
                            }
                        }
                        guard value.revision == start.revision else { continue }
                        let result: DraftResponse = try await client.draftRequest(chat, body: [
                            "base": .string(start.base), "revision": .string(start.revision),
                            "text": .string(start.text), "files": .array(refs.map(\.json))
                        ])
                        guard result.revision == start.revision else { throw DesktopAIWorkspaceClient.ClientError.invalidResponse }
                    }
                    value.base = start.revision
                    warning = ""
                    persist()
                    if value.dirty { continue }
                } else if let body = remote.body {
                    var files: [AIChatImageDraft] = []
                    var refs: [String: DesktopDraftFile] = [:]
                    for ref in body.files {
                        if let old = start.files.first(where: { start.refs[$0.id] == ref && FileManager.default.fileExists(atPath: $0.url.path) }) {
                            files.append(old)
                        } else {
                            files.append(try await client.downloadDraftFile(ref, chat: chat, directory: directory))
                        }
                        guard let file = files.last, refs[file.id] == nil else { throw DesktopAIWorkspaceClient.ClientError.invalidResponse }
                        refs[file.id] = ref
                    }
                    guard value.revision == start.revision else { continue }
                    value = Snapshot(base: remote.revision, revision: remote.revision, text: body.text, files: files, refs: refs)
                    warning = ""
                } else { warning = "" }
                return
            }
        } catch {
            warning = "Draft sync interrupted. Your edits will retry automatically."
        }
    }
}
