import XCTest
@testable import Spelunk

final class MarkdownHTMLTests: XCTestCase {
    func testGitHubExtensions() {
        let html = MarkdownHTML.render("""
        | a | b |
        |---|---|
        | 1 | 2 |

        - [x] done
        - [ ] open

        ~~gone~~ and https://example.com
        """)
        XCTAssertTrue(html.contains("<table>"))
        XCTAssertTrue(html.contains("<td>2</td>"))
        XCTAssertTrue(html.contains("type=\"checkbox\" checked=\"\" disabled=\"\""))
        XCTAssertTrue(html.contains("<del>gone</del>"))
        XCTAssertTrue(html.contains("<a href=\"https://example.com\">"))
    }

    func testHeadingIdsAreGitHubSlugsAndUnique() {
        let html = MarkdownHTML.render("# Getting `Started`, Fast!\n\n## Setup\n\n## Setup\n")
        XCTAssertTrue(html.contains("id=\"getting-started-fast\""))
        XCTAssertTrue(html.contains("id=\"setup\""))
        XCTAssertTrue(html.contains("id=\"setup-1\""))
    }

    func testRustFenceIsHighlightedAndEscaped() {
        let html = MarkdownHTML.render("```rust\nfn main() { let v: Vec<u8> = vec![]; }\n```\n")
        XCTAssertTrue(html.contains("<pre lang=\"rust\"><code>"))
        XCTAssertTrue(html.contains("<span class=\"tok-keyword\">fn</span>"))
        XCTAssertTrue(html.contains("Vec</span>&lt;"))
        XCTAssertFalse(html.contains("<u8>"))
    }

    func testUnknownFenceStaysPlainCode() {
        let html = MarkdownHTML.render("```text\n<b>raw</b>\n```\n")
        XCTAssertTrue(html.contains("&lt;b&gt;raw&lt;/b&gt;"))
        XCTAssertFalse(html.contains("tok-"))
    }

    func testRawHTMLKeptButScriptFiltered() {
        let html = MarkdownHTML.render("<p align=\"center\"><img src=\"logo.png\"></p>\n\n<script>alert(1)</script>\n")
        XCTAssertTrue(html.contains("<p align=\"center\"><img src=\"logo.png\"></p>"))
        XCTAssertFalse(html.contains("<script>"))
    }
}
