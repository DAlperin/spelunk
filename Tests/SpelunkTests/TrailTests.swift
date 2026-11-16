import XCTest
@testable import Spelunk

final class TrailTests: XCTestCase {
    private func place(_ path: String, _ line: Int, _ arrival: TrailArrival, _ title: String? = nil) -> TrailEntry {
        TrailEntry(location: CodeLocation(path: path, range: SourceRange(line: line)), arrival: arrival, title: title ?? "\(path):\(line)")
    }

    func testArrivalComesFromTheEdgeThenTheReason() {
        XCTAssertEqual(TrailArrival(edge: .definition, reason: .manual), .definition)
        XCTAssertEqual(TrailArrival(edge: .caller, reason: .reference), .caller)
        XCTAssertEqual(TrailArrival(edge: .callee, reason: .reference), .callee)
        XCTAssertEqual(TrailArrival(edge: .implementation, reason: .manual), .implementation)
        XCTAssertEqual(TrailArrival(edge: .manual, reason: .search), .search)
        XCTAssertEqual(TrailArrival(edge: nil, reason: .browse), .file)
        XCTAssertEqual(TrailArrival(edge: nil, reason: .hunk), .hunk)
        XCTAssertEqual(TrailArrival(edge: nil, reason: .step), .step)
        XCTAssertEqual(TrailArrival(edge: .manual, reason: .citation), .citation)
        XCTAssertEqual(TrailArrival(edge: nil, reason: .manual), .jump)
    }

    func testStepsKeepOrderAndHowEachPlaceWasReached() {
        let steps = Trail.steps([
            place("sql.rs", 0, .file, "sql.rs"),
            place("sql.rs", 1060, .search, "Planner::aggregate"),
            place("sql.rs", 914, .caller, "Planner::expr"),
            place("plan.rs", 244, .definition, "Expr::eval"),
            place("plan.rs", 138, .callee, "bin"),
        ])
        XCTAssertEqual(steps.map(\.title), ["sql.rs", "Planner::aggregate", "Planner::expr", "Expr::eval", "bin"])
        XCTAssertEqual(steps.map(\.edge), [.start, .manual, .caller, .definition, .callee])
        XCTAssertEqual(steps.map(\.location.line), [0, 1060, 914, 244, 138])
        XCTAssertTrue(steps.allSatisfy { $0.verified && $0.note.isEmpty })
    }

    func testStepsLeaveOutAPlaceRepeatedOnTheSameLine() {
        let steps = Trail.steps([
            place("a.rs", 3, .definition),
            place("a.rs", 3, .hunk),
            place("b.rs", 3, .reference),
            place("a.rs", 3, .jump),
        ])
        XCTAssertEqual(steps.map(\.location.path), ["a.rs", "b.rs", "a.rs"])
        XCTAssertEqual(steps.map(\.edge), [.start, .reference, .manual])
    }

    func testStepsKeepTheSameLineInAnotherVersion() {
        var old = place("a.rs", 3, .hunk)
        old.location.version = .revision("abc")
        XCTAssertEqual(Trail.steps([place("a.rs", 3, .file), old]).count, 2)
    }

    func testTitleNamesBothEnds() {
        XCTAssertEqual(Trail.title([place("a.rs", 1, .file, "start"), place("b.rs", 2, .definition, "end")]), "Trail from start to end")
        XCTAssertEqual(Trail.title([place("a.rs", 1, .file, "f"), place("a.rs", 9, .jump, "f")]), "Trail through f")
    }

    func testRewindByOneMovesThePlaceLeftOntoTheOtherStack() {
        var back = [place("a.rs", 1, .file), place("b.rs", 2, .definition)]
        var forward: [TrailEntry] = []
        let here = place("c.rs", 3, .caller)
        XCTAssertEqual(Trail.rewind(&back, onto: &forward, from: here, by: 1), place("b.rs", 2, .definition))
        XCTAssertEqual(back, [place("a.rs", 1, .file)])
        XCTAssertEqual(forward, [here])
    }

    func testRewindBySeveralIsUndoneOnePlaceAtATime() {
        let a = place("a.rs", 1, .file), b = place("b.rs", 2, .definition), c = place("c.rs", 3, .caller), d = place("d.rs", 4, .search)
        var back = [a, b, c]
        var forward: [TrailEntry] = []
        XCTAssertEqual(Trail.rewind(&back, onto: &forward, from: d, by: 3), a)
        XCTAssertTrue(back.isEmpty)
        // Forward now retraces b, c, d in the order they were visited.
        var here = a
        for expected in [b, c, d] {
            let next = Trail.rewind(&forward, onto: &back, from: here, by: 1)
            XCTAssertEqual(next, expected)
            here = expected
        }
        XCTAssertEqual(back, [a, b, c])
        XCTAssertTrue(forward.isEmpty)
    }

    func testRewindPastTheEndDoesNothing() {
        var back = [place("a.rs", 1, .file)]
        var forward: [TrailEntry] = []
        XCTAssertNil(Trail.rewind(&back, onto: &forward, from: place("b.rs", 2, .jump), by: 2))
        XCTAssertNil(Trail.rewind(&back, onto: &forward, from: nil, by: 0))
        XCTAssertEqual(back.count, 1)
        XCTAssertTrue(forward.isEmpty)
    }
}
