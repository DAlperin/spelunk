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
