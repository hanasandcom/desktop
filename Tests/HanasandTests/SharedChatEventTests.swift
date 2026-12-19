import XCTest
@testable import Hanasand

final class SharedChatEventTests: XCTestCase {
    @MainActor
    func testBrowserFrameWithoutPrivateBrokerAndClose() async {
        let model = DesktopAgentModel(visualFixture: ())
        model.selectedAIWorkspaceConversationID = "chat"
        model.aiMessages = [AIChatMessage(id: "answer", role: .assistant, content: "", isPending: true)]
        let envelope = #""type":"prompt_browser","conversationId":"chat","assistantMessageId":"answer","toolId":"open""#
        let page = #""id":"session","title":"Example","host":"example.org""#
        let frame = #""encoding":"jpeg","image":"/9j/2Q==","width":320,"height":180"#
        let live = "{\(envelope),\"browser\":{\(page),\"state\":\"live\",\"frame\":{\(frame)}}}"
        await model.handleAISocketText(live.replacingOccurrences(of: "chat", with: "other"))
        XCTAssertTrue(model.aiBrowserPreviews.isEmpty)
        await model.handleAISocketText(live)
        XCTAssertEqual(model.aiBrowserPreviews["answer"]?.first?.browser.state, "live")
        await model.handleAISocketText("{\(envelope),\"browser\":{\(page),\"state\":\"closed\"}}")
        XCTAssertEqual(model.aiBrowserPreviews["answer"]?.first?.browser.state, "closed")
        XCTAssertEqual(model.aiBrowserPreviews["answer"]?.first?.browser.frame?.width, 320)
    }

    @MainActor
    func testImageSlotsAreTransient() async {
        let model = DesktopAgentModel(visualFixture: ())
        model.selectedAIWorkspaceConversationID = "chat"
        let start = DispatchTime.now().uptimeNanoseconds
        await model.handleAISocketText(#"{"type":"image_slots","conversationId":"chat","messageId":"photo","count":25}"#)
        await model.handleAISocketText(#"{"type":"image_preview","conversationId":"chat","messageId":"photo","index":24,"preview":"data:image/jpeg;base64,/9j/2Q=="}"#)
        print("Local slot and preview model update (ms)", Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
        XCTAssertEqual(model.aiMessages.first?.attachments.count, 25)
        XCTAssertNotNil(model.aiImagePreviews["photo"]?[24])
        model.handleAIImageSlots(conversationID: "chat", messageID: "photo", count: 0)
        XCTAssertTrue(model.aiMessages.isEmpty)
        XCTAssertNil(model.aiWorkspacePersistenceTask)
        model.handleAIImageSlots(conversationID: "chat", messageID: "expired", count: 1)
        model.aiImageSlotCreatedAt["expired"] = .distantPast
        model.clearAIImageSlot(messageID: "expired", conversationID: "chat")
        XCTAssertTrue(model.aiMessages.isEmpty)
        XCTAssertNil(model.aiWorkspacePersistenceTask)
    }
}
