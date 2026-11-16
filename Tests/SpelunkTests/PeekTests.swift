import XCTest
@testable import Spelunk

final class PeekTests: XCTestCase {
    private func item(_ path: String, _ line: Int, edge: TraceEdge = .caller) -> PeekItem {
        PeekItem(location: CodeLocation(path: path, range: SourceRange(line: line)), title: "f", edge: edge, source: .textSearch)
    }

    func testEmptyListIsNoState() {
        XCTAssertNil(PeekState(items: [], label: "caller of f"))
    }

    func testIndexIsClamped() {
        let items = [item("a.rs", 1), item("b.rs", 2)]
        XCTAssertEqual(PeekState(items: items, index: 9, label: "x")?.index, 1)
        XCTAssertEqual(PeekState(items: items, index: -3, label: "x")?.index, 0)
    }

    func testStepWraps() throws {
        var s = try XCTUnwrap(PeekState(items: [item("a.rs", 1), item("b.rs", 2), item("c.rs", 3)], index: 2, label: "caller of f"))
        XCTAssertEqual(s.position, "caller of f · 3 of 3")
        s.step(1)
        XCTAssertEqual(s.current.location.path, "a.rs")
        s.step(-1)
        XCTAssertEqual(s.current.location.path, "c.rs")
        s.step(-4)
        XCTAssertEqual(s.index, 1)
    }

    func testSingleResultHasNoCount() throws {
        let s = try XCTUnwrap(PeekState(items: [item("a.rs", 1, edge: .definition)], label: "definition of Store"))
        XCTAssertEqual(s.position, "definition of Store")
    }

    func testVersionsAreDistinctItems() {
        var other = item("a.rs", 1)
        other.location.version = .revision("abc")
        XCTAssertNotEqual(item("a.rs", 1).id, other.id)
    }

    @MainActor func testCallerStopsAtEachCallSite() {
        let def = CodeLocation(path: "a.rs", range: SourceRange(line: 10))
        let sites = [CodeLocation(path: "a.rs", range: SourceRange(line: 12)), CodeLocation(path: "a.rs", range: SourceRange(line: 30))]
        let node = CallNode(name: "run", detail: "", location: def, callSites: sites, source: .textSearch, payload: nil, ancestry: [])
        XCTAssertEqual(Workspace.peekItems(for: node, direction: .incoming).map(\.location), sites)
        XCTAssertEqual(Workspace.peekItems(for: node, direction: .outgoing).map(\.location), [def])
        XCTAssertEqual(Workspace.peekItems(for: node, direction: .outgoing).first?.edge, .callee)
        let bare = CallNode(name: "run", detail: "", location: def, callSites: [], source: .textSearch, payload: nil, ancestry: [])
        XCTAssertEqual(Workspace.peekItems(for: bare, direction: .incoming).map(\.location), [def])
    }
}
