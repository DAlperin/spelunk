import XCTest
@testable import Spelunk

final class VersionLineTests: XCTestCase {
    private let diff = """
    diff --git a/src/a.rs b/src/a.rs
    --- a/src/a.rs
    +++ b/src/a.rs
    @@ -3,5 +3,7 @@
     fn keep() {
    -    old();
    +    new_one();
    +    new_two();
    +    new_three();
         shared();
     }
     // tail
    """

    func testLinesOutsideHunksShiftByTheHunksBeforeThem() {
        let f = DiffParser.parse(diff)[0]
        XCTAssertEqual(f.counterpart(of: 0, fromOld: true), 0)
        XCTAssertEqual(f.counterpart(of: 0, fromOld: false), 0)
        XCTAssertEqual(f.counterpart(of: 20, fromOld: true), 22)
        XCTAssertEqual(f.counterpart(of: 22, fromOld: false), 20)
    }

    func testLinesInsideAHunkMapThroughTheNearestSharedLineAbove() {
        let f = DiffParser.parse(diff)[0]
        // Old line 3 is `old();`; the shared line above it is `fn keep() {`, line 2 on both sides.
        XCTAssertEqual(f.counterpart(of: 3, fromOld: true), 2)
        // New line 5 is `new_three();`.
        XCTAssertEqual(f.counterpart(of: 5, fromOld: false), 2)
        // `shared();` is old line 4 and new line 6.
        XCTAssertEqual(f.counterpart(of: 4, fromOld: true), 6)
        XCTAssertEqual(f.counterpart(of: 6, fromOld: false), 4)
    }
}

final class ReviewDigestTests: XCTestCase {
    private func hunk(_ path: String, _ n: Int) -> Hunk {
        Hunk(id: "\(path)#\(n)", path: path, oldStart: n, oldCount: 1, newStart: n, newCount: 1, header: "",
             lines: [DiffLine(kind: .added, text: "line \(n)", oldLine: nil, newLine: n)])
    }

    func testTierCountsListOnlyTiersWithHunksMostImportantFirst() {
        let hs = [hunk("a.rs", 1), hunk("a.rs", 2), hunk("b.rs", 3), hunk("c.md", 4)]
        let tiers: [String: ChangeTier] = ["a.rs#1": .behavior, "a.rs#2": .critical, "b.rs#3": .behavior, "c.md#4": .docs]
        let counts = ReviewDigest.tierCounts(hs, tier: { tiers[$0.id]! }, viewed: { $0.id == "b.rs#3" })
        XCTAssertEqual(counts, [
            TierCount(tier: .critical, total: 1, viewed: 0),
            TierCount(tier: .behavior, total: 2, viewed: 1),
            TierCount(tier: .docs, total: 1, viewed: 0),
        ])
    }

    func testFilesAreOrderedByTheirMostImportantHunk() {
        let files = [
            FileDiff(oldPath: "docs.md", newPath: "docs.md", status: .modified, hunks: [hunk("docs.md", 1)]),
            FileDiff(oldPath: "small.rs", newPath: "small.rs", status: .modified, hunks: [hunk("small.rs", 1)]),
            FileDiff(oldPath: "big.rs", newPath: "big.rs", status: .modified, hunks: [hunk("big.rs", 1), hunk("big.rs", 2), hunk("big.rs", 3)]),
            FileDiff(oldPath: "bin", newPath: "bin", status: .modified, isBinary: true),
        ]
        func tier(_ h: Hunk) -> ChangeTier { h.path == "docs.md" ? .docs : h.id == "big.rs#3" ? .supporting : .critical }
        let maps = ReviewDigest.fileMaps(files, tier: tier, viewed: { $0.id == "big.rs#1" })
        XCTAssertEqual(maps.map(\.path), ["big.rs", "small.rs", "docs.md"])
        XCTAssertEqual(maps[0].tiers.map(\.tier), [.critical, .supporting])
        XCTAssertEqual(maps[0].total, 3)
        XCTAssertEqual(maps[0].viewed, 1)
    }
}

final class ExcerptTests: XCTestCase {
    private let diff = """
    diff --git a/src/a.rs b/src/a.rs
    --- a/src/a.rs
    +++ b/src/a.rs
    @@ -3,4 +3,5 @@
     fn keep() {
    -    old();
    +    new_one();
    +    new_two();
         shared();
     }
    """

    func testLinesCarryTheNumberOfTheVersionTheyBelongTo() {
        let h = DiffParser.parse(diff)[0].hunks[0]
        let e = HunkExcerpt(h)
        XCTAssertEqual(e.hidden, 0)
        XCTAssertEqual(e.lines.map(\.kind), [.context, .removed, .added, .added, .context, .context])
        // Zero-based: the removed line is old line 3, the added ones new lines 3 and 4.
        XCTAssertEqual(e.lines.map(\.line), [2, 3, 3, 4, 5, 6])
        XCTAssertEqual(e.lines[2].text, "    new_one();")
    }

    func testALongHunkShowsItsFirstLinesAndCountsTheRest() {
        let h = DiffParser.parse(diff)[0].hunks[0]
        let e = HunkExcerpt(h, limit: 4)
        XCTAssertEqual(e.lines.count, 4)
        XCTAssertEqual(e.hidden, 2)
        XCTAssertEqual(HunkExcerpt(h, limit: 6).hidden, 0)
    }

    func testHighlightingKeepsTheTextAndExpandsTabs() {
        let doc = SourceDocument(path: "a.rs", text: "fn main() {\n\tlet x = 1;\n}\n")
        let line = ExcerptLine(kind: .added, line: 1, text: "\tlet x = 1;")
        XCTAssertEqual(String(ExcerptCard.highlighted(line, in: doc).characters), "    let x = 1;")
        // A line that is not the document's line at that number is shown as it is in the diff.
        let stale = ExcerptLine(kind: .added, line: 0, text: "let y = 2;")
        XCTAssertEqual(String(ExcerptCard.highlighted(stale, in: doc).characters), "let y = 2;")
        XCTAssertEqual(String(ExcerptCard.highlighted(stale, in: nil).characters), "let y = 2;")
    }
}

final class CardStepTests: XCTestCase {
    private func hunk(_ n: Int) -> Hunk {
        Hunk(id: "h\(n)", path: "a.rs", oldStart: n, oldCount: 0, newStart: n, newCount: 1, header: "",
             lines: [DiffLine(kind: .added, text: "line \(n)", oldLine: nil, newLine: n)])
    }

    func testStepsStayOnThePageUntilTheyRunOffAnEnd() {
        let cards = [hunk(1), hunk(2), hunk(3)]
        XCTAssertEqual(ReviewDigest.step(cards, from: "h1", by: 1)?.id, "h2")
        XCTAssertEqual(ReviewDigest.step(cards, from: "h2", by: -1)?.id, "h1")
        XCTAssertNil(ReviewDigest.step(cards, from: "h3", by: 1))
        XCTAssertNil(ReviewDigest.step(cards, from: "h1", by: -1))
    }

    func testASelectionOffThePageEntersAtTheNearEnd() {
        let cards = [hunk(1), hunk(2), hunk(3)]
        XCTAssertEqual(ReviewDigest.step(cards, from: nil, by: 1)?.id, "h1")
        XCTAssertEqual(ReviewDigest.step(cards, from: "elsewhere", by: -1)?.id, "h3")
        XCTAssertNil(ReviewDigest.step([], from: nil, by: 1))
    }
}
