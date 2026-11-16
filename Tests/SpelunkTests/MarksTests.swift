import XCTest
@testable import Spelunk

final class MarksTests: XCTestCase {
    private func step(_ path: String, _ line: Int, title: String = "item") -> TraceStep {
        TraceStep(title: title, location: CodeLocation(path: path, range: SourceRange(line: line, col: 4)), edge: .manual, source: .manual)
    }

    func testFirstMarkMakesTheMarksPathAfterTheOthers() {
        var traces = [Trace(title: "A flow", origin: .manual)]
        XCTAssertTrue(Marks.toggle(step("a.rs", 3), in: &traces))
        XCTAssertEqual(traces.map(\.title), ["A flow", "Marks"])
        XCTAssertTrue(traces[1].isMarks)
        XCTAssertEqual(traces[1].steps.map(\.location.line), [3])
    }

    func testMarksAreKeptInTheOrderAdded() {
        var traces: [Trace] = []
        Marks.toggle(step("a.rs", 3), in: &traces)
        Marks.toggle(step("b.rs", 9), in: &traces)
        Marks.toggle(step("a.rs", 1), in: &traces)
        XCTAssertEqual(traces.count, 1)
        XCTAssertEqual(traces[0].steps.map { "\($0.location.path):\($0.location.line)" }, ["a.rs:3", "b.rs:9", "a.rs:1"])
    }

    func testMarkingAMarkedLineRemovesIt() {
        var traces: [Trace] = []
        Marks.toggle(step("a.rs", 3), in: &traces)
        Marks.toggle(step("b.rs", 9), in: &traces)
        var again = step("a.rs", 3)
        again.location.range = SourceRange(line: 3, col: 20)
        XCTAssertFalse(Marks.toggle(again, in: &traces))
        XCTAssertEqual(traces[0].steps.map(\.location.path), ["b.rs"])
    }

    func testTheSameLineInAnotherVersionIsAnotherMark() {
        var traces: [Trace] = []
        Marks.toggle(step("a.rs", 3), in: &traces)
        var old = step("a.rs", 3)
        old.location.version = .revision("abc")
        XCTAssertTrue(Marks.toggle(old, in: &traces))
        XCTAssertEqual(traces[0].steps.count, 2)
    }

    func testOtherPathsAreLeftAlone() {
        var flow = Trace(title: "A flow", origin: .manual)
        flow.steps = [step("a.rs", 3)]
        var traces = [flow]
        Marks.toggle(step("a.rs", 3), in: &traces)
        XCTAssertEqual(traces[0].steps.count, 1)
        XCTAssertEqual(traces[1].steps.count, 1)
        Marks.toggle(step("a.rs", 3), in: &traces)
        XCTAssertEqual(traces[0].steps.count, 1)
        XCTAssertTrue(traces[1].steps.isEmpty)
    }

    func testAStoredBookmarkBecomesAStepWithItsContextAsTheNote() {
        let loc = CodeLocation(path: "src/plan.rs", range: SourceRange(line: 138, col: 7))
        let b = Bookmark(title: "bin", location: loc, context: "PR #12", anchor: nil)
        let s = Marks.step(b)
        XCTAssertEqual(s.id, b.id)
        XCTAssertEqual(s.title, "bin")
        XCTAssertEqual(s.location, loc)
        XCTAssertEqual(s.note, "PR #12")
        XCTAssertEqual(s.edge, .manual)
        XCTAssertTrue(s.verified)
    }

    func testAdoptingBookmarksAppendsThemOnce() {
        let b1 = Bookmark(title: "one", location: CodeLocation(path: "a.rs", range: SourceRange(line: 1)), context: "")
        let b2 = Bookmark(title: "two", location: CodeLocation(path: "a.rs", range: SourceRange(line: 3)), context: "main")
        var traces = [Trace(title: "A flow", origin: .claude)]
        Marks.toggle(step("a.rs", 3, title: "already"), in: &traces)
        Marks.adopt([b1, b2], into: &traces)
        Marks.adopt([b1, b2], into: &traces)
        XCTAssertEqual(traces.count, 2)
        XCTAssertEqual(traces[1].steps.map(\.title), ["already", "one"])
    }

    func testAdoptingNothingMakesNoPath() {
        var traces: [Trace] = []
        Marks.adopt([], into: &traces)
        XCTAssertTrue(traces.isEmpty)
    }

    func testMarksPathSurvivesEncoding() throws {
        var traces: [Trace] = []
        Marks.toggle(step("a.rs", 3), in: &traces)
        let back = try JSONDecoder().decode(Trace.self, from: JSONEncoder().encode(traces[0]))
        XCTAssertTrue(back.isMarks)
        XCTAssertEqual(back.steps.count, 1)
    }

    func testKeysFollowTheStepNumbers() {
        XCTAssertEqual(Marks.key(0), "1")
        XCTAssertEqual(Marks.key(8), "9")
        XCTAssertEqual(Marks.key(9), "0")
        XCTAssertNil(Marks.key(10))
    }
}
