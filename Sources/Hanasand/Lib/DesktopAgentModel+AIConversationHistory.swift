import Foundation

extension DesktopAgentModel {
    func loadAIConversationHistory() async {
        let loadID = UUID()
        aiWorkspaceConversationLoadID = loadID
        isLoadingAIWorkspaceConversations = true
        aiWorkspaceConversationsError = ""
        defer {
            if aiWorkspaceConversationLoadID == loadID {
                isLoadingAIWorkspaceConversations = false
            }
        }

        do {
            let client = try DesktopAIWorkspaceClient(settings: settings)
            let workspace = try await client.loadWorkspace()
            guard aiWorkspaceConversationLoadID == loadID else { return }
            aiWorkspaceConversations = workspace.conversations
                .sorted { $0.updatedAt > $1.updatedAt }
            if let selectedAIWorkspaceConversationID, pendingChatReply == nil,
               !aiWorkspaceConversations.contains(where: { $0.id == selectedAIWorkspaceConversationID }) {
                self.selectedAIWorkspaceConversationID = nil
            }
        } catch {
            guard aiWorkspaceConversationLoadID == loadID else { return }
            aiWorkspaceConversationsError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func refreshSelectedAIConversationFromServer() async {
        guard let conversationID = selectedAIWorkspaceConversationID else { return }
        let pendingID = pendingChatReply?.id
        await loadAIConversationHistory()
        guard !Task.isCancelled, selectedAIWorkspaceConversationID == conversationID,
              pendingChatReply?.id == pendingID else { return }
        let saved = aiWorkspaceConversations.first { $0.id == conversationID }
        if pendingID != nil {
            reconcileChatReply(aiWorkspaceConversationsError.isEmpty && !isLoadingAIWorkspaceConversations ? saved : nil)
        } else if !isRunning, let saved, aiWorkspaceConversationsError.isEmpty {
            selectAIWorkspaceConversation(saved)
        }
    }

    func selectAIWorkspaceConversation(_ conversation: DesktopAIConversation) {
        selectedAIWorkspaceConversationID = conversation.id
        let latestID = conversation.messages.last?.id
        aiMessages = conversation.messages.compactMap { message in
            let progressLabel = Self.stringValue(message.metadata["toolProgressLabel"])
            let activities = Self.toolActivities(message.metadata["toolActivities"])
            let attachments = Self.chatAttachments(message.metadata["files"])
            let artifacts = message.role == "assistant" ? Self.aiArtifacts(message.metadata["artifacts"]) : []
            guard !message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || message.pending || progressLabel != nil || !activities.isEmpty || !attachments.isEmpty || !artifacts.isEmpty else { return nil }
            let role: AIChatMessage.Role = message.role == "user" ? .user : .assistant
            let active = message.pending && message.id == latestID && !interruptedReplies.contains(message.id)
            let stopped = message.pending && !active && message.content.isEmpty
            return AIChatMessage(
                id: message.id,
                role: role,
                content: stopped ? selectedLanguage.locale.desktopText("Stopped") : message.content,
                createdAt: Self.aiConversationDate(message.createdAt),
                isPending: active,
                isError: message.error,
                toolProgressLabel: active ? progressLabel : nil,
                toolActivities: activities,
                attachments: attachments,
                artifacts: artifacts
            )
        }
        isRunning = pendingChatReply != nil
        aiActiveConversationID = isRunning ? conversation.id : nil
        if let reply = pendingChatReply, Date().timeIntervalSince(reply.createdAt) >= 720 {
            reconcileChatReply(conversation)
        }
        aiTrace = []
        pendingIDEEdit = nil
    }

    func startNewAIWorkspaceConversation() {
        selectedAIWorkspaceConversationID = nil
        isRunning = false
        aiActiveConversationID = nil
        aiMessages = []
        aiTrace = []
        pendingIDEEdit = nil
        prompt = ""
    }

    func persistAIWorkspacePrompt(conversationID: String, title: String, userMessage: AIChatMessage, assistantMessage: AIChatMessage) async {
        do {
            let client = try DesktopAIWorkspaceClient(settings: settings)
            var conversation: DesktopAIConversation
            if let index = aiWorkspaceConversations.firstIndex(where: { $0.id == conversationID }) {
                conversation = aiWorkspaceConversations[index]
                if conversation.title == "New chat" {
                    conversation.title = String(title.prefix(72))
                }
                conversation.updatedAt = ISO8601DateFormatter().string(from: Date())
                Self.upsert(Self.workspaceMessage(userMessage), into: &conversation.messages)
                Self.upsert(Self.workspaceMessage(assistantMessage), into: &conversation.messages)
                aiWorkspaceConversations[index] = conversation
                // Message upserts set the initial title server-side without overwriting a rename.
            } else {
                conversation = DesktopAIConversation(id: conversationID, ownerId: settings.userID, title: String(title.prefix(72)))
                conversation.messages = [Self.workspaceMessage(userMessage), Self.workspaceMessage(assistantMessage)]
                aiWorkspaceConversations.insert(conversation, at: 0)
                try await client.saveConversation(conversation)
            }
            try await client.saveMessage(Self.workspaceMessage(userMessage), conversationID: conversationID)
            try await client.saveMessage(Self.workspaceMessage(assistantMessage), conversationID: conversationID)
        } catch {
            aiWorkspaceConversationsError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func queueAIWorkspaceMessagePersistence(_ message: AIChatMessage, conversationID: String) {
        let previous = aiWorkspacePersistenceTask
        aiWorkspacePersistenceTask = Task { @MainActor [weak self] in
            await previous?.value
            await self?.persistAIWorkspaceMessage(message, conversationID: conversationID)
        }
    }

    func persistAIWorkspaceMessage(_ message: AIChatMessage, conversationID: String) async {
        do {
            let client = try DesktopAIWorkspaceClient(settings: settings)
            var saved = Self.workspaceMessage(message)
            if message.isPending, let progress = lastChatActivity[message.id] {
                saved.metadata["lastProgressAt"] = .number(progress.timeIntervalSince1970 * 1000)
            }
            try await client.saveMessage(saved, conversationID: conversationID)
            guard let index = aiWorkspaceConversations.firstIndex(where: { $0.id == conversationID }) else { return }
            var conversation = aiWorkspaceConversations[index]
            if let messageIndex = conversation.messages.firstIndex(where: { $0.id == message.id }) {
                conversation.messages[messageIndex] = saved
            } else {
                conversation.messages.append(saved)
            }
            conversation.updatedAt = ISO8601DateFormatter().string(from: Date())
            aiWorkspaceConversations[index] = conversation
        } catch {
            aiWorkspaceConversationsError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    var selectedAIWorkspaceConversationTitle: String? {
        guard let selectedAIWorkspaceConversationID else { return nil }
        return aiWorkspaceConversations.first(where: { $0.id == selectedAIWorkspaceConversationID })?.title
    }

    private static func aiConversationDate(_ value: String) -> Date {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? Date()
    }

    private static func stringValue(_ value: DesktopAIJSONValue?) -> String? {
        guard case .string(let result)? = value else { return nil }
        return result
    }

    private static func toolActivities(_ value: DesktopAIJSONValue?) -> [AIToolActivity] {
        guard case .array(let values)? = value else { return [] }
        return values.compactMap { value in
            guard case .object(let object) = value,
                  case .string(let id)? = object["id"],
                  case .string(let label)? = object["label"],
                  case .string(let state)? = object["state"] else { return nil }
            let targets: [AIToolActivityTarget]
            if case .array(let targetValues)? = object["targets"] {
                targets = targetValues.compactMap { targetValue in
                    guard case .object(let target) = targetValue,
                          case .string(let targetID)? = target["id"],
                          case .string(let name)? = target["name"],
                          case .string(let type)? = target["type"], type == "vm" || type == "host" else { return nil }
                    let targetState: String?
                    if case .string(let value)? = target["state"] { targetState = value } else { targetState = nil }
                    let canManage: Bool?
                    if case .bool(let value)? = target["canManage"] { canManage = value } else { canManage = nil }
                    return AIToolActivityTarget(id: targetID, name: name, type: type, state: targetState, canManage: canManage)
                }
            } else {
                targets = []
            }
            var activity = AIToolActivity(id: id, label: label, state: state, targets: Array(targets.prefix(100)))
            if case .string(let reply)? = object["reply"] { activity.reply = reply }
            return activity
        }
    }

    private static func chatAttachments(_ value: DesktopAIJSONValue?) -> [AIChatAttachment] {
        guard case .array(let values)? = value else { return [] }
        return values.compactMap { value in
            guard case .object(let object) = value,
                  case .string(let id)? = object["id"],
                  case .string(let name)? = object["name"],
                  case .string(let type)? = object["type"],
                  !id.isEmpty, id.utf8.count <= 160,
                  type.lowercased().hasPrefix("image/") else { return nil }
            return AIChatAttachment(id: id, name: String(name.prefix(240)), type: String(type.prefix(100)))
        }.prefix(25).map { $0 }
    }

    private static func aiArtifacts(_ value: DesktopAIJSONValue?) -> [AIArtifact] {
        guard case .array(let values)? = value else { return [] }
        return values.compactMap { value in
            guard case .object(let object) = value,
                  case .string(let kind)? = object["kind"],
                  ["mail_search_results", "mail_message", "app_navigation", "host_power_preview", "visualization"].contains(kind) else { return nil }
            return AIArtifact(
                kind: kind,
                title: stringValue(object["title"]),
                label: stringValue(object["label"]),
                path: stringValue(object["path"]),
                url: stringValue(object["url"]),
                content: stringValue(object["content"]),
                summary: stringValue(object["summary"]),
                data: object["data"].flatMap { value in
                    if case .object(let data) = value { return data }
                    return nil
                }
            ).validatedForChat
        }.prefix(20).map { $0 }
    }

    func openAIArtifact(_ artifact: AIArtifact, result: DesktopAIJSONValue? = nil) {
        guard let kind = artifact.kind else { return }
        if kind == "app_navigation" {
            guard let destination = Self.stringValue(artifact.data?["destination"]) else { return }
            switch destination {
            case "chat": selectedSection = .command
            case "control": selectedSection = .control
            case "dashboard": selectedSection = .dashboard
            case "workspace": selectedSection = .browser
            case "ide": selectedSection = .ide
            case "mail": selectedSection = .mail
            case "documents": selectedSection = .documents
            case "images": selectedSection = .images
            case "infrastructure": selectedSection = .server
            case "updates": selectedSection = .updates
            case "settings": selectedSection = .settings
            default: break
            }
            return
        }
        if kind == "host_power_preview" {
            selectedSection = .server
            selectedDashboardPath = "/system/hosts"
            return
        }
        let resultObject = result.flatMap { Self.objectValue($0) }
        let targetValue = kind == "mail_search_results" ? resultObject?["openTarget"] : artifact.data?["openTarget"]
        guard kind == "mail_search_results" || kind == "mail_message",
              let target = targetValue.flatMap({ Self.objectValue($0) }),
              let query = target["query"].flatMap({ Self.objectValue($0) }),
              let mailboxUser = Self.stringValue(query["mailboxUser"]), !mailboxUser.isEmpty,
              let messageID = Self.stringValue(query["messageId"]), !messageID.isEmpty else { return }
        openNativeHanasandRoute(BrowserNativeRoute(
            path: "/mail",
            label: "Mail",
            detailID: nil,
            caseContext: nil,
            section: nil,
            query: ["mailboxUser": mailboxUser, "messageId": messageID, "mailboxId": Self.stringValue(query["mailboxId"]) ?? ""]
        ))
    }

    private static func objectValue(_ value: DesktopAIJSONValue?) -> [String: DesktopAIJSONValue]? {
        guard case .object(let result)? = value else { return nil }
        return result
    }

    static func workspaceMessage(_ message: AIChatMessage) -> DesktopAIMessage {
        var metadata: [String: DesktopAIJSONValue] = [:]
        if let label = message.toolProgressLabel, !label.isEmpty {
            metadata["toolProgressLabel"] = .string(label)
        }
        if !message.toolActivities.isEmpty {
            metadata["toolActivities"] = .array(message.toolActivities.map { activity in
                .object([
                    "id": .string(activity.id),
                    "label": .string(activity.label),
                    "reply": activity.reply.map(DesktopAIJSONValue.string) ?? .null,
                    "state": .string(activity.state),
                    "targets": .array(activity.targets.map { target in
                        .object([
                            "id": .string(target.id),
                            "name": .string(target.name),
                            "type": .string(target.type),
                            "state": target.state.map(DesktopAIJSONValue.string) ?? .null,
                            "canManage": target.canManage.map(DesktopAIJSONValue.bool) ?? .null,
                        ])
                    }),
                ])
            })
        }
        if !message.attachments.isEmpty {
            metadata["files"] = .array(message.attachments.map { attachment in
                .object([
                    "id": .string(attachment.id),
                    "name": .string(attachment.name),
                    "type": .string(attachment.type),
                ])
            })
        }
        if !message.artifacts.isEmpty {
            metadata["artifacts"] = .array(message.artifacts.prefix(20).map { artifact in
                var value: [String: DesktopAIJSONValue] = [:]
                if let kind = artifact.kind { value["kind"] = .string(kind) }
                if let title = artifact.title { value["title"] = .string(title) }
                if let label = artifact.label { value["label"] = .string(label) }
                if let path = artifact.path { value["path"] = .string(path) }
                if let url = artifact.url { value["url"] = .string(url) }
                if let content = artifact.content { value["content"] = .string(String(content.prefix(20_000))) }
                if let summary = artifact.summary { value["summary"] = .string(summary) }
                if let data = artifact.data { value["data"] = .object(data) }
                return .object(value)
            })
        }
        return DesktopAIMessage(
            id: message.id,
            role: message.role.rawValue,
            content: message.content,
            pending: message.isPending,
            error: message.isError,
            metadata: metadata,
            createdAt: ISO8601DateFormatter().string(from: message.createdAt)
        )
    }

    private static func upsert(_ message: DesktopAIMessage, into messages: inout [DesktopAIMessage]) {
        if let index = messages.firstIndex(where: { $0.id == message.id }) {
            messages[index] = message
        } else {
            messages.append(message)
        }
    }
}
