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
