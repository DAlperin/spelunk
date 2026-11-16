import Foundation

/// How a place in the trail was reached.
enum TrailArrival: String, Sendable {
    case file, search, definition, caller, callee, reference, implementation, hunk, step, thread, citation, jump

    init(edge: TraceEdge?, reason: NavReason) {
        switch edge {
        case .definition: self = .definition
        case .caller: self = .caller
        case .callee: self = .callee
        case .reference: self = .reference
        case .implementation: self = .implementation
        default:
            switch reason {
            case .browse: self = .file
            case .search: self = .search
            case .hunk: self = .hunk
            case .step: self = .step
            case .thread: self = .thread
            case .citation: self = .citation
            case .definition: self = .definition
            case .reference: self = .reference
            default: self = .jump
            }
        }
    }

    var label: String {
        switch self {
        case .file: "file"
        case .search: "search"
        case .definition: "definition"
        case .caller: "caller"
        case .callee: "callee"
        case .reference: "reference"
        case .implementation: "implementation"
        case .hunk: "hunk"
        case .step: "path step"
        case .thread: "thread"
        case .citation: "Claude"
        case .jump: "jump"
        }
    }

    var glyph: String {
        switch self {
        case .file: "doc.text"
        case .search: "magnifyingglass"
        case .definition: TraceEdge.definition.glyph
        case .caller: TraceEdge.caller.glyph
        case .callee: TraceEdge.callee.glyph
        case .reference: TraceEdge.reference.glyph
        case .implementation: TraceEdge.implementation.glyph
        case .hunk: "plus.forwardslash.minus"
        case .step: "point.topleft.down.to.point.bottomright.curvepath"
        case .thread: "bubble.left"
        case .citation: "sparkles"
        case .jump: "arrow.right"
        }
    }

    /// The edge of a code-path step made from a place reached this way.
    var edge: TraceEdge {
        switch self {
        case .definition: .definition
        case .caller: .caller
        case .callee: .callee
        case .reference: .reference
        case .implementation: .implementation
        default: .manual
        }
    }
}

/// One place in the trail: where it is, what it is called and how it was reached.
struct TrailEntry: Hashable, Sendable {
    var location: CodeLocation
    var arrival: TrailArrival
    /// The enclosing item's name, or the file's.
    var title: String
}

enum Trail {
    /// How many places the trail's menu lists, and the most a kept path starts with.
    static let shown = 12

    /// Steps for a code path that retraces `places`, oldest first. A place on the same line of the
    /// same file as the one before it is left out, the first step is the path's start, and each
    /// later step keeps how it was reached.
    static func steps(_ places: [TrailEntry]) -> [TraceStep] {
        var steps: [TraceStep] = []
        for p in places {
            if let last = steps.last, last.location.path == p.location.path, last.location.line == p.location.line,
               last.location.version == p.location.version { continue }
            steps.append(TraceStep(title: p.title, location: p.location, edge: steps.isEmpty ? .start : p.arrival.edge, source: .manual))
        }
        return steps
    }

    /// Takes the place `count` entries from the top of `stack` and returns it. The place being left
    /// and the places passed over go onto `other`, so the same move on `other` retraces them in order.
    static func rewind(_ stack: inout [TrailEntry], onto other: inout [TrailEntry], from here: TrailEntry?, by count: Int) -> TrailEntry? {
        guard count > 0, stack.count >= count else { return nil }
        if let here { other.append(here) }
        other.append(contentsOf: stack.suffix(count - 1).reversed())
        stack.removeLast(count - 1)
        return stack.removeLast()
    }

    /// A title for the path kept from `places`: where it starts and where it ends.
    static func title(_ places: [TrailEntry]) -> String {
        guard let first = places.first, let last = places.last else { return "Trail" }
        return first.title == last.title ? "Trail through \(last.title)" : "Trail from \(first.title) to \(last.title)"
    }
}

extension Workspace {
    /// The place the editor is at, as a trail entry.
    var trailHere: TrailEntry? {
        guard let loc = currentLocation, let d = document else { return nil }
        let title = d.syntax.enclosingItem(line: loc.line)?.qualifiedName ?? d.path.lastPathComponent
        return TrailEntry(location: loc, arrival: currentArrival, title: title)
    }

    /// The most recent places, newest first, starting with the one the editor is at.
    var trail: [TrailEntry] {
        Array(([trailHere].compactMap { $0 } + backStack.reversed()).prefix(Trail.shown))
    }

    func goBack() { goBack(by: 1) }

    /// Returns to the place `count` entries back; the places passed over become Forward's.
    func goBack(by count: Int) {
        guard let target = Trail.rewind(&backStack, onto: &forwardStack, from: trailHere, by: count) else { return }
        open(target.location, record: false, reason: .history)
        currentArrival = target.arrival
    }

    func goForward() {
        guard let target = Trail.rewind(&forwardStack, onto: &backStack, from: trailHere, by: 1) else { return }
        open(target.location, record: false, reason: .history)
        currentArrival = target.arrival
    }

    /// Makes a new code path from the trail, oldest place first, and opens it on its last step,
    /// which is where the editor is.
    func keepTrailAsCodePath() {
        let places = Array(trail.reversed())
        var steps = Trail.steps(places)
        guard steps.count > 1 else {
            statusMessage = "The trail has one place; go somewhere first"
            return
        }
        for i in steps.indices {
            guard let d = steps[i].location.isWorkingCopy ? docs.document(steps[i].location.path) : nil else { continue }
            steps[i].snippet = d.lineText(steps[i].location.line).trimmingCharacters(in: .whitespaces)
            steps[i].anchor = CodeAnchor.make(steps[i].location, in: d)
        }
        var t = Trace(title: Trail.title(places), origin: .recorded)
        t.steps = steps
        traces.add(t)
        traces.currentStep = steps.count - 1
        Guide.shared.note(.addedPathStep)
        statusMessage = "Kept the last \(steps.count) places as a code path"
    }
}
