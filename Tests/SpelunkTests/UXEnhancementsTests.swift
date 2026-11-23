import XCTest
@testable import Spelunk

final class WorkspaceSymbolSearchTests: XCTestCase {
    func testParseBareAndQualifiedQueries() {
        let bare = WorkspaceSymbolQuery.parse("resolved_attachment_path")
        XCTAssertEqual(bare.qualifiers, [])
        XCTAssertEqual(bare.item, "resolved_attachment_path")
        XCTAssertEqual(bare.lspQuery, "resolved_attachment_path")
        XCTAssertFalse(bare.isQualified)

        let rustMod = WorkspaceSymbolQuery.parse("attachment::resolved_attachment_path")
        XCTAssertEqual(rustMod.qualifiers, ["attachment"])
        XCTAssertEqual(rustMod.item, "resolved_attachment_path")
        XCTAssertEqual(rustMod.lspQuery, "resolved_attachment_path")
        XCTAssertTrue(rustMod.isQualified)

        let deep = WorkspaceSymbolQuery.parse("tables::attachment::gen_macos")
        XCTAssertEqual(deep.qualifiers, ["tables", "attachment"])
        XCTAssertEqual(deep.item, "gen_macos")
        XCTAssertEqual(deep.lspQuery, "gen_macos")

        let trailing = WorkspaceSymbolQuery.parse("attachment::")
        XCTAssertEqual(trailing.qualifiers, ["attachment"])
        XCTAssertEqual(trailing.item, "")
        XCTAssertEqual(trailing.lspQuery, "attachment")

        let dotted = WorkspaceSymbolQuery.parse("Workspace.open")
        XCTAssertEqual(dotted.qualifiers, ["Workspace"])
        XCTAssertEqual(dotted.item, "open")
        XCTAssertEqual(dotted.lspQuery, "open")

        let cratePrefixed = WorkspaceSymbolQuery.parse("crate::tables::attachment::gen_macos")
        XCTAssertEqual(cratePrefixed.qualifiers, ["tables", "attachment"])
        XCTAssertEqual(cratePrefixed.item, "gen_macos")
    }

    func testModuleItemMatchingByPathAndContainer() {
        let q = WorkspaceSymbolQuery.parse("attachment::gen_macos")
        let matchByPath = q.matchScore(name: "gen_macos_attachment", container: "Attachment", path: "imessage-database/src/tables/attachment.rs")
        let mismatch = q.matchScore(name: "gen_macos_attachment", container: "Message", path: "imessage-database/src/tables/message.rs")
        XCTAssertNotNil(matchByPath)
        XCTAssertNil(mismatch)

        // Matching by enclosing type / container even when file name differs.
        let typeQ = WorkspaceSymbolQuery.parse("Engine::bump")
        let matchByContainer = typeQ.matchScore(name: "bump", container: "Engine", path: "src/core.rs")
        let wrongContainer = typeQ.matchScore(name: "bump", container: "Other", path: "src/core.rs")
        XCTAssertNotNil(matchByContainer)
        XCTAssertNil(wrongContainer)

        // Multi-segment qualifier matching file path + container in order.
        let deepQ = WorkspaceSymbolQuery.parse("tables::Attachment::bump")
        XCTAssertNotNil(deepQ.matchScore(name: "bump", container: "Attachment", path: "src/tables/mod.rs"))
        XCTAssertNil(deepQ.matchScore(name: "bump", container: "Attachment", path: "src/other/mod.rs"))

        // Exact container match outranks looser path-only match.
        let prefQ = WorkspaceSymbolQuery.parse("foo::run")
        let exact = prefQ.matchScore(name: "run", container: "foo", path: "src/a.rs")!
        let fuzzy = prefQ.matchScore(name: "run_all", container: nil, path: "src/foobar/x.rs")!
        XCTAssertGreaterThan(exact, fuzzy)
    }

    func testTrailingSeparatorListsModuleItems() {
        let q = WorkspaceSymbolQuery.parse("tables::")
        XCTAssertNotNil(q.matchScore(name: "anything", container: nil, path: "src/tables/mod.rs"))
        XCTAssertNil(q.matchScore(name: "anything", container: nil, path: "src/util/mod.rs"))
    }
}

final class InlineDiffTests: XCTestCase {
    func testSingleTokenReplacement() {
        let old = "let count = items.len();"
        let new = "let total = items.len();"
        let (oldR, newR) = InlineDiff.diffLines(old, new)
        XCTAssertEqual(oldR.map { (old as NSString).substring(with: $0) }, ["count"])
        XCTAssertEqual(newR.map { (new as NSString).substring(with: $0) }, ["total"])
    }

    func testSnakeCasePartialChange() {
        let old = "fn gen_macos_path(p: &str)"
        let new = "fn gen_ios_path(p: &str)"
        let (oldR, newR) = InlineDiff.diffLines(old, new)
        XCTAssertEqual(oldR.map { (old as NSString).substring(with: $0) }, ["macos"])
        XCTAssertEqual(newR.map { (new as NSString).substring(with: $0) }, ["ios"])
    }

    func testFullRewriteSuppressesEmphasis() {
        let old = "    foo_bar_baz(1, 2, 3)"
        let new = "    completely_different_call()"
        let (oldR, newR) = InlineDiff.diffLines(old, new)
        XCTAssertTrue(oldR.isEmpty)
        XCTAssertTrue(newR.isEmpty)
    }

    func testForHunkPairsUnequalBlockLines() {
        let lines = [
            DiffLine(kind: .context, text: "fn f() {", oldLine: 0, newLine: 0),
            DiffLine(kind: .removed, text: "    let x = compute(1);", oldLine: 1, newLine: nil),
            DiffLine(kind: .added, text: "    // newly added comment", oldLine: nil, newLine: 1),
            DiffLine(kind: .added, text: "    let x = compute(2);", oldLine: nil, newLine: 2),
            DiffLine(kind: .context, text: "}", oldLine: 2, newLine: 3),
        ]
        let hunk = Hunk(id: "a#0", path: "a.rs", oldStart: 1, oldCount: 3, newStart: 1, newCount: 4, header: "", lines: lines)
        let diff = InlineDiff.forHunk(hunk)
        XCTAssertEqual(diff.removed[1]?.map { ("    let x = compute(1);" as NSString).substring(with: $0) }, ["1"])
        XCTAssertNil(diff.added[1])
        XCTAssertEqual(diff.added[2]?.map { ("    let x = compute(2);" as NSString).substring(with: $0) }, ["2"])
    }
}

final class ReviewNotesExportTests: XCTestCase {
    func testMarkdownFormatting() {
        let c1 = PendingComment(path: "src/b.rs", line: 20, startLine: 18, side: "RIGHT", body: "Handle empty input.")
        let c2 = PendingComment(path: "src/a.rs", line: 5, side: "LEFT", body: "Why was this guard removed?")
        let md = ReviewNotesExport.markdown(title: "Fix parser", targetLabel: "Working copy", comments: [c1, c2]) { c in
            c.path == "src/a.rs" ? "if x == 0 { return; }" : nil
        }
        XCTAssertTrue(md.contains("## Review notes: Fix parser (Working copy)"))
        XCTAssertTrue(md.contains("### `src/a.rs`"))
        XCTAssertTrue(md.contains("- **`src/a.rs:5`** *(before)*"))
        XCTAssertTrue(md.contains("```rs"))
        XCTAssertTrue(md.contains("if x == 0 { return; }"))
        XCTAssertTrue(md.contains("- **`src/b.rs:18-20`**"))
        // Sorted by file path: a.rs before b.rs.
        let aIdx = md.range(of: "src/a.rs")!.lowerBound
        let bIdx = md.range(of: "src/b.rs")!.lowerBound
        XCTAssertLessThan(aIdx, bIdx)
    }
}

final class ExternalEditorTests: XCTestCase {
    func testExpandCustomCommand() {
        let args = ExternalEditor.expandCustomCommand(#"code -g "{path}:{line}:{col}""#, path: "/tmp/my repo/foo.rs", line: 42, col: 7)
        XCTAssertEqual(args, ["code", "-g", "/tmp/my repo/foo.rs:42:7"])
    }
}

final class CitationLinkifyTests: XCTestCase {
    func testSupportsAllExtensionsAndSkipsURLs() {
        let input = "See proofs/Foo.lean:12, web/App.tsx:45-50, core/x.cpp:9 and https://example.com:8080/foo."
        let out = CitedText.linkifyCitations(input)
        XCTAssertTrue(out.contains("[Foo.lean:12](spelunk:///proofs/Foo.lean:12)"), out)
        XCTAssertTrue(out.contains("[App.tsx:45](spelunk:///web/App.tsx:45)"), out)
        XCTAssertTrue(out.contains("[x.cpp:9](spelunk:///core/x.cpp:9)"), out)
        XCTAssertFalse(out.contains("spelunk:///example.com"), out)
    }
}

@MainActor
final class ReviewFilterAndLocalNotesTests: XCTestCase {
    func testFiltersAndLocalNotes() {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("spelunk-test-\(UUID().uuidString)")
        let session = ReviewSession(root: root, target: .jj(from: "@-", to: "@"))
        let h1 = Hunk(id: "h1", path: "src/auth.rs", oldStart: 1, oldCount: 1, newStart: 1, newCount: 1, header: "",
                      lines: [DiffLine(kind: .removed, text: "a", oldLine: 0, newLine: nil),
                              DiffLine(kind: .added, text: "unsafe { b() }", oldLine: nil, newLine: 0)])
        let h2 = Hunk(id: "h2", path: "README.md", oldStart: 1, oldCount: 1, newStart: 1, newCount: 1, header: "",
                      lines: [DiffLine(kind: .added, text: "docs", oldLine: nil, newLine: 0)])
        session.files = [
            FileDiff(oldPath: "src/auth.rs", newPath: "src/auth.rs", status: .modified, hunks: [h1]),
            FileDiff(oldPath: "README.md", newPath: "README.md", status: .modified, hunks: [h2]),
        ]
        session.analyses[h1.id] = HunkAnalysis(tier: .critical, reasons: ["unsafe block"], enclosing: "Auth::check")
        session.analyses[h2.id] = HunkAnalysis(tier: .docs, reasons: ["markdown"], enclosing: nil)

        // Text filter
        session.filterQuery = "auth unsafe"
        XCTAssertTrue(session.matchesFilter(h1))
        XCTAssertFalse(session.matchesFilter(h2))
        session.clearFilters()

        // Tier filter
        session.filterTier = .lowSignal
        XCTAssertFalse(session.matchesFilter(h1))
        XCTAssertTrue(session.matchesFilter(h2))
        session.filterTier = .tier(.critical)
        XCTAssertTrue(session.matchesFilter(h1))
        XCTAssertFalse(session.matchesFilter(h2))
        session.clearFilters()

        // Unviewed filter
        session.viewed.insert(h1.contentKey)
        session.filterUnviewedOnly = true
        XCTAssertFalse(session.matchesFilter(h1))
        XCTAssertTrue(session.matchesFilter(h2))

        // Local notes work without a PR
        session.addPending(PendingComment(path: "src/auth.rs", line: 1, side: "RIGHT", body: "Check invariants"))
        XCTAssertEqual(session.activePendingComments.count, 1)
        XCTAssertEqual(session.pending(for: h1).count, 1)
        session.clearPendingComments()
        XCTAssertTrue(session.activePendingComments.isEmpty)
    }
}

@MainActor
final class CodeViewScrollLayoutTests: XCTestCase {
    func testOpeningFileLaysOutFullScrollableHeightImmediately() {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("spelunk-layout-\(UUID().uuidString)")
        let ws = Workspace(root: root)
        let sample = "fn sample() -> i32 {\n    let x = 1;\n    x + 1\n}\n"
        let doc = SourceDocument(path: "src/lib.rs", text: String(repeating: sample, count: 500)) // 2000 lines
        let display = DisplayDoc(doc: doc, phantoms: [:])

        let storage = NSTextStorage()
        let lm = CodeLayoutManager()
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        tc.widthTracksTextView = false
        lm.addTextContainer(tc)
        let tv = SourceTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), textContainer: tc)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = true
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        scroll.documentView = tv

        let coord = CodeView.Coordinator(ws: ws, secondary: false)
        coord.textView = tv
        coord.load(display, into: tv, keepScroll: false)

        // Entire 2000-line file must be laid out immediately with exact full height (not a short estimate).
        XCTAssertEqual(lm.firstUnlaidCharacterIndex(), storage.length)
        XCTAssertGreaterThan(tv.frame.height, 30_000)
        // Scrolling to the bottom must reach the actual last line immediately.
        let maxY = max(0, tv.frame.height - scroll.contentView.bounds.height)
        scroll.contentView.setBoundsOrigin(NSPoint(x: 0, y: maxY))
        let lastGlyph = lm.glyphIndexForCharacter(at: storage.length - 1)
        let lastRect = lm.lineFragmentRect(forGlyphAt: lastGlyph, effectiveRange: nil, withoutAdditionalLayout: true)
        XCTAssertLessThanOrEqual(lastRect.maxY, tv.frame.height)
        XCTAssertGreaterThanOrEqual(lastRect.minY, maxY - 40)
    }
}
