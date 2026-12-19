import XCTest
@testable import Hanasand

final class ChatHistoryUpdateTests: XCTestCase {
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
