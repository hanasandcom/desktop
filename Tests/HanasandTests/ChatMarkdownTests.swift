import XCTest
@testable import Hanasand

final class ChatMarkdownTests: XCTestCase {
    @MainActor
    func testTableAndStrongEmphasisInAssistantResponse() throws {
        let text = """
        | URL | Page Title |
        |-----|------------|
        | https://example.com | **Example Domain** |
        | https://example.org | **Example Domain** |

        **Welcome to Python.org**
        """
        let segment = try XCTUnwrap(AIChatContentParser.segments(from: text).first)
        let blocks = PublicArticleMarkdown.blocks(from: segment.content)
        guard blocks.count == 2, case let .table(headers, _, rows) = blocks[0],
              case let .paragraph(title) = blocks[1] else { return XCTFail("Expected a table followed by a paragraph") }
        XCTAssertEqual(headers, ["URL", "Page Title"])
        XCTAssertEqual(rows.count, 2)
        let cell = DesktopMarkdownBlock.inline(rows[0][1])
        XCTAssertEqual(String(cell.characters), "Example Domain")
        XCTAssertTrue(cell.runs.first?.inlinePresentationIntent?.contains(.stronglyEmphasized) == true)
        XCTAssertEqual(String(DesktopMarkdownBlock.inline(title).characters), "Welcome to Python.org")
    }

    func testIncompleteTableWhileStreamingRemainsText() {
        let blocks = PublicArticleMarkdown.blocks(from: "| A | B |\n| : | --- |")
        guard case .paragraph = blocks.first else { return XCTFail("Expected fallback to text") }
    }
}
