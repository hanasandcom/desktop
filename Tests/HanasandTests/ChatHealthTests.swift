import XCTest
@testable import Hanasand

@MainActor final class ChatHealthTests: XCTestCase {
    private func conversation(age: Double = 0) -> DesktopAIConversation {
        var chat = DesktopAIConversation(id: "chat", ownerId: "fixture", title: "Test")
        chat.messages = [DesktopAIMessage(id: "a", role: "assistant", content: "Partial", pending: true,
            createdAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-age)))]
        return chat
    }

    func testStopPreservesPartialAndIgnoresLateEvents() async {
        let model = DesktopAgentModel(visualFixture: ())
        let chat = conversation()
        model.selectAIWorkspaceConversation(chat)
        let job = Task<Void, Never> { try? await Task.sleep(for: .seconds(20)) }
        model.chatJobs["a"] = job
        model.stopChatReply()
        XCTAssertTrue(job.isCancelled)
        XCTAssertNil(model.pendingChatReply)
        model.selectAIWorkspaceConversation(chat)
        await model.handleAISocketText(#"{"type":"prompt_started","conversationId":"chat","assistantMessageId":"a"}"#)
        await model.handleAISocketText(#"{"type":"prompt_delta","conversationId":"chat","assistantMessageId":"a","delta":"late"}"#)
        XCTAssertFalse(model.isRunning)
        XCTAssertEqual(model.aiMessages.last?.content, "Partial")
    }

    func testRepeatedHeartbeatExtendsAnOldLocalJobUntilItGoesQuiet() async {
        let model = DesktopAgentModel(visualFixture: ())
        var chat = conversation(age: 1800)
        chat.messages[0].metadata["lastProgressAt"] = .number(Date().addingTimeInterval(-600).timeIntervalSince1970 * 1000)
        model.selectAIWorkspaceConversation(chat)
        XCTAssertTrue(model.isRunning)
        let job = Task<Void, Never> { try? await Task.sleep(for: .seconds(20)) }
        defer { job.cancel() }
        model.chatJobs["a"] = job
        let event = #"{"type":"prompt_tool","conversationId":"chat","assistantMessageId":"a","toolId":"task","toolState":"running","toolProgressLabel":"Working"}"#
        await model.handleAISocketText(event)
        model.lastChatActivity["a"] = Date().addingTimeInterval(-600)
        await model.handleAISocketText(event)
        model.reconcileChatReply(chat, now: Date().addingTimeInterval(300))
        XCTAssertFalse(job.isCancelled)
        model.reconcileChatReply(chat, now: Date().addingTimeInterval(721))
        XCTAssertTrue(job.isCancelled)
    }

    func testExpiredHistoryAndRecentProgress() {
        let model = DesktopAgentModel(visualFixture: ())
        let chat = conversation(age: 54150)
        model.lastChatActivity["a"] = Date()
        model.selectAIWorkspaceConversation(chat)
        XCTAssertTrue(model.isRunning)
        model.lastChatActivity["a"] = nil
        model.selectAIWorkspaceConversation(chat)
        XCTAssertFalse(model.isRunning)
        XCTAssertNil(model.pendingChatReply)
        XCTAssertNil(model.aiWorkspacePersistenceTask)
    }

    func testMissingCompletionAndConversationSwitch() {
        let model = DesktopAgentModel(visualFixture: ())
        var chat = conversation()
        model.selectAIWorkspaceConversation(chat)
        chat.messages[0].pending = false
        chat.messages[0].content = "Final"
        model.reconcileChatReply(chat)
        XCTAssertEqual(model.aiMessages.last?.content, "Final")
        XCTAssertFalse(model.isRunning)
        model.selectAIWorkspaceConversation(conversation())
        model.startNewAIWorkspaceConversation()
        model.reconcileChatReply(chat)
        XCTAssertTrue(model.aiMessages.isEmpty)
        XCTAssertFalse(model.isRunning)
    }

    func testIdlePoolClearsQuietTurnButKeepsRecentWork() throws {
        let model = DesktopAgentModel(visualFixture: ())
        let chat = conversation(age: 120)
        model.selectAIWorkspaceConversation(chat)
        model.aiSocketConnected = true
        let data = Data(#"[{"name":"test","model":{"status":"idle"}}]"#.utf8)
        model.aiClients = try JSONDecoder().decode([AIConnectedClient].self, from: data)
        model.lastChatActivity["a"] = Date()
        model.reconcileChatReply(chat)
        XCTAssertTrue(model.isRunning)
        model.lastChatActivity.removeAll()
        model.reconcileChatReply(chat)
        XCTAssertFalse(model.isRunning)
    }

    func testErroredClientsAreVisibleButNeverSelectedForRuntime() throws {
        let model = DesktopAgentModel(visualFixture: ())
        let data = Data(#"[{"name":"failed","model":{"status":"error"}},{"name":"warming","model":{"status":"preparing"}},{"name":"ready","model":{"status":"idle"}}]"#.utf8)
        model.aiClients = try JSONDecoder().decode([AIConnectedClient].self, from: data).sortedForRuntime

        XCTAssertEqual(model.aiClients.count, 3, "Keep unhealthy clients visible for diagnostics")
        XCTAssertEqual(model.aiClients.readyForRuntime.map(\.name), ["ready"])

        model.aiClients = try JSONDecoder().decode([AIConnectedClient].self, from: Data(#"[{"name":"failed","model":{"status":"error"}}]"#.utf8))
        model.updateAISummaryFromClients()
        XCTAssertTrue(model.aiClients.readyForRuntime.isEmpty)
        XCTAssertEqual(model.aiSummary, "Model unavailable")
    }
}
