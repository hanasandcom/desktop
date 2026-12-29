import XCTest
@testable import Hanasand

final class ChatHistoryUpdateTests: XCTestCase {
    @MainActor
    func testOnlyHistoryChangesInvalidateTheListAndOnlyAffectedRowsChange() async {
        let model = DesktopAgentModel(visualFixture: ())
        var chats = (0..<500).map { DesktopAIConversation(id: String($0), ownerId: "owner") }
        chats[42].workspaceMeta["sidebarPinnedAt"] = .string("pinned")
        chats[65].archivedAt = "archived"
        model.aiWorkspaceConversations = chats
        let before = ChatHistoryState(model)
        XCTAssertEqual(before.ordered(archived: true).map(\.id), ["65"])
        XCTAssertEqual(before.ordered(archived: false).prefix(3).map(\.id), ["42", "0", "1"])
        model.aiMessages = [AIChatMessage(id: "draft", role: .assistant, content: "Working", isPending: true)]
        XCTAssertEqual(before, ChatHistoryState(model))
        model.selectedAIWorkspaceConversationID = "1"
        let selected = ChatHistoryState(model)
        XCTAssertNotEqual(before, selected)
        model.savingChatIDs.insert("42")
        let saving = ChatHistoryState(model)
        XCTAssertNotEqual(selected, saving)
        func rows(_ state: ChatHistoryState) -> [ChatHistoryRow] {
            state.conversations.map { chat in
                ChatHistoryRow(model: model, chat: chat, selected: chat.id == state.selectedID,
                               saving: state.saving.contains(chat.id))
            }
        }
        XCTAssertEqual(zip(rows(before), rows(saving)).filter { $0 != $1 }.map { $0.0.chat.id }, ["1", "42"])
        model.aiWorkspaceConversations[99].title = "Updated"
        XCTAssertNotEqual(saving, ChatHistoryState(model))
    }

    @MainActor
    func testLiveMetadataForSelectedAndOtherChats() async {
        let model = DesktopAgentModel(visualFixture: ())
        model.aiWorkspaceConversations = (0..<500).map { DesktopAIConversation(id: String($0), ownerId: "owner", title: "Before") }
        model.selectedAIWorkspaceConversationID = "0"
        model.aiMessages = [AIChatMessage(id: "draft", role: .assistant, content: "Working", isPending: true)]
        let event = #"{"type":"conversation_updated","conversationId":"499","title":"After","pinned":true,"archived":false,"sidebarPinnedAt":"2026-12-19T02:00:00.123Z","archivedAt":null,"updatedAt":"2026-12-19T02:00:00.123Z"}"#
        let start = DispatchTime.now().uptimeNanoseconds
        await model.handleAISocketText(event)
        print("Desktop rename decode and model update ms", Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
        XCTAssertEqual(model.aiWorkspaceConversations.last?.title, "After")
        XCTAssertEqual(model.aiWorkspaceConversations.last?.isSidebarPinned, true)
        XCTAssertEqual(model.selectedAIWorkspaceConversationTitle, "Before")
        await model.handleAISocketText(event.replacingOccurrences(of: "499", with: "0"))
        XCTAssertEqual(model.selectedAIWorkspaceConversationTitle, "After")
        XCTAssertEqual(model.aiMessages.first?.content, "Working")
        XCTAssertNil(model.aiWorkspacePersistenceTask)
    }
}
