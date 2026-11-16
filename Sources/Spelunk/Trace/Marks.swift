import Foundation

/// A bookmark row as the store's `items` table holds it under the kind "bookmark". Rows of that
/// kind are read once and become steps of the Marks path.
struct Bookmark: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
    var location: CodeLocation
    /// The review or revision the bookmark was made in.
    var context: String
    /// Finds the bookmark again after its file changes.
    var anchor: CodeAnchor?
}

/// Marks are the steps of one code path per repository, the one whose origin is `marks`: places
/// kept with ⇧⌘B or a double-click in the gutter, in the order they were added.
enum Marks {
    static let title = "Marks"

    /// The step a stored bookmark becomes: same id, place and anchor, with the review or revision it
    /// was made in as its note.
    static func step(_ b: Bookmark) -> TraceStep {
        TraceStep(id: b.id, title: b.title, location: b.location, note: b.context, edge: .manual, source: .manual, anchor: b.anchor)
    }

    /// The digit that, with ⌘, goes to the mark at `index` while Marks is the open path: 1 to 9 for
    /// the first nine and 0 for the tenth, matching the numbers on the steps.
    static func key(_ index: Int) -> Character? {
        index < 9 ? Character(String(index + 1)) : index == 9 ? "0" : nil
    }

    /// Whether `step` marks the same line of the same text as `location`.
    static func marks(_ step: TraceStep, _ location: CodeLocation) -> Bool {
        step.location.path == location.path && step.location.line == location.line
            && (step.location.version ?? .workingCopy) == (location.version ?? .workingCopy)
    }

    /// Adds `step` to the Marks path, or removes the mark already on its line. The path is made
    /// when the first mark is added, after the other paths. Returns true when the mark was added.
    @discardableResult
    static func toggle(_ step: TraceStep, in traces: inout [Trace]) -> Bool {
        guard let i = traces.firstIndex(where: \.isMarks) else {
            var t = Trace(title: title, origin: .marks)
            t.steps = [step]
            traces.append(t)
            return true
        }
        traces[i].updated = Date()
        if let j = traces[i].steps.firstIndex(where: { marks($0, step.location) }) {
            traces[i].steps.remove(at: j)
            return false
        }
        traces[i].steps.append(step)
        return true
    }

    /// Folds stored bookmarks into the Marks path, after the marks it has. A bookmark whose id or
    /// line is already marked is left out.
    static func adopt(_ bookmarks: [Bookmark], into traces: inout [Trace]) {
        guard !bookmarks.isEmpty else { return }
        if !traces.contains(where: \.isMarks) { traces.append(Trace(title: title, origin: .marks)) }
        guard let i = traces.firstIndex(where: \.isMarks) else { return }
        for b in bookmarks where !traces[i].steps.contains(where: { $0.id == b.id || marks($0, b.location) }) {
            traces[i].steps.append(step(b))
        }
    }
}

extension Trace {
    /// The path that holds the repository's marks.
    var isMarks: Bool { origin == .marks }
}

extension TraceStore {
    var marks: Trace? { traces.first(where: \.isMarks) }

    @discardableResult
    func toggleMark(_ step: TraceStep) -> Bool {
        let added = Marks.toggle(step, in: &traces)
        save()
        return added
    }
}

extension Workspace {
    /// Marks the cursor line, or removes the mark on it. The open path and the inspector stay as they are.
    func toggleMark() {
        guard let d = document, let p = cursor else { return }
        let item = d.syntax.enclosingItem(line: p.line)
        let loc = CodeLocation(path: d.path, range: SourceRange(line: p.line, col: p.col), version: d.isWorkingCopy ? nil : d.version)
        let step = TraceStep(title: item?.qualifiedName ?? context?.name ?? d.path.lastPathComponent, location: loc, edge: .manual, source: .manual,
                             snippet: d.lineText(p.line).trimmingCharacters(in: .whitespaces), anchor: CodeAnchor.make(loc, in: d))
        let added = traces.toggleMark(step)
        let count = traces.marks?.steps.count ?? 0
        statusMessage = (added ? "Marked " : "Removed the mark on ") + loc.short + " · \(count) in Marks"
    }

    /// Opens the Marks path in the Paths tab.
    func showMarks() {
        guard let m = traces.marks else { statusMessage = "No marks yet. ⇧⌘B marks the cursor line."; return }
        traces.activeID = m.id
        inspectorPane = .paths
        showInspector = true
    }
}
