import Foundation

/// One place the peek drawer can show.
struct PeekItem: Identifiable, Equatable, Sendable {
    var location: CodeLocation
    /// The symbol or enclosing item at the location.
    var title: String
    /// How the location relates to what was asked about, recorded when it is opened for real.
    var edge: TraceEdge
    var source: IntelSource
    var id: String { location.id + "@" + (location.version.map { "\($0)" } ?? "") }
}

/// What the peek drawer is showing: a list of results and the one in view.
struct PeekState: Equatable, Sendable {
    var items: [PeekItem]
    var index: Int
    /// What the items are, in the singular: "caller of as_deref", "definition of Store".
    var label: String

    init?(items: [PeekItem], index: Int = 0, label: String) {
        guard !items.isEmpty else { return nil }
        self.items = items
        self.index = min(max(index, 0), items.count - 1)
        self.label = label
    }

    var current: PeekItem { items[index] }

    /// "caller of as_deref · 4 of 18", or the label alone for a single result.
    var position: String { items.count > 1 ? "\(label) · \(index + 1) of \(items.count)" : label }

    /// Moves through the results, wrapping at either end.
    mutating func step(_ d: Int) {
        let n = items.count
        index = ((index + d) % n + n) % n
    }
}

extension Workspace {
    /// Shows `items` in the drawer under the editor. The editor's file, position and hunk stay as
    /// they are, and nothing is added to history.
    func showPeek(_ items: [PeekItem], at index: Int = 0, label: String) {
        peek = PeekState(items: items, index: index, label: label)
        if peek != nil { peekFocus += 1 }
    }

    func closePeek() { peek = nil }

    func stepPeek(_ d: Int) { peek?.step(d) }

    /// Goes to the peeked location in the editor, as a click on its row would, and closes the drawer.
    func openPeeked() {
        guard let item = peek?.current else { return }
        peek = nil
        open(item.location, edge: item.edge, title: item.title, source: item.source, reason: item.edge == .definition ? .definition : .reference)
    }

    /// Peeks the definition of the symbol at `p` in the open file. Several definitions become the
    /// drawer's list.
    func peekDefinition(at p: SourcePos) {
        guard let d = document, let (name, range) = d.word(at: p) else { return }
        let target = intelTarget(d, name: name, range: range)
        statusMessage = "Resolving \(name)…"
        Task {
            let (found, src) = await target.hub.definitions(path: d.path, at: target.pos, name: name)
            statusMessage = nil
            let items = found.map { PeekItem(location: Self.tagged($0, target.version), title: name, edge: .definition, source: src) }
            guard !items.isEmpty else { statusMessage = "No definition found for \(name)"; return }
            showPeek(items, label: "definition of \(name)")
        }
    }

    /// Peeks a reference from the context pane; the drawer steps through the pane's references in
    /// the order it lists them.
    func peekReference(_ hit: ReferenceHit) {
        let all = (context?.references ?? []).sorted { ($0.location.path, $0.location.line) < ($1.location.path, $1.location.line) }
        let list = all.contains(hit) ? all : [hit]
        let name = context?.name ?? "symbol"
        let items = list.map { PeekItem(location: $0.location, title: $0.enclosing ?? name, edge: $0.isDefinition ? .definition : .reference, source: $0.source) }
        showPeek(items, at: list.firstIndex(of: hit) ?? 0, label: "reference to \(name)")
    }

    /// Peeks a caller or callee row from the context pane; the drawer steps through the list the
    /// row is in, one stop per call site.
    func peekCall(_ node: CallNode, direction: CallDirection) {
        let (siblings, subject) = callList(containing: node)
        let nodes = siblings.isEmpty ? [node] : siblings
        var items: [PeekItem] = []
        var index = 0
        for n in nodes {
            if n === node { index = items.count }
            items += Self.peekItems(for: n, direction: direction)
        }
        let kind = direction == .incoming ? "caller" : "callee"
        showPeek(items, at: index, label: subject.map { "\(kind) of \($0)" } ?? kind)
    }

    /// The places a call row stands for: each call site of a caller, or a callee's definition.
    static func peekItems(for node: CallNode, direction: CallDirection) -> [PeekItem] {
        guard direction == .incoming, !node.callSites.isEmpty else {
            return [PeekItem(location: node.location, title: node.name, edge: direction == .incoming ? .caller : .callee, source: node.source)]
        }
        return node.callSites.map { PeekItem(location: $0, title: node.name, edge: .caller, source: node.source) }
    }

    /// The context pane list that holds `node`, and the name of what the list is about.
    private func callList(containing node: CallNode) -> ([CallNode], String?) {
        var lists: [([CallNode], String?)] = []
        if let c = context {
            lists.append((c.callers, c.name))
            lists.append((c.callees, c.name))
        }
        if let cc = changeContext {
            let enclosing = cc.enclosing.map { $0.split(separator: ":").last.map(String.init) ?? $0 }
            lists.append((cc.callers, enclosing))
            lists.append((cc.tests, enclosing))
            for change in cc.callChanges { lists.append((change.callers, change.name)) }
        }
        func search(_ nodes: [CallNode], _ subject: String?) -> ([CallNode], String?)? {
            if nodes.contains(where: { $0 === node }) { return (nodes, subject) }
            for n in nodes {
                if let children = n.children, let found = search(children, n.name) { return found }
            }
            return nil
        }
        for (nodes, subject) in lists {
            if let found = search(nodes, subject) { return found }
        }
        return ([], nil)
    }

    /// The text a peeked location belongs to: the working copy, or a side of an open review.
    func peekDocument(for loc: CodeLocation) async -> SourceDocument? {
        guard let v = loc.version, v != .workingCopy else { return docs.document(loc.path) }
        let open = [review].compactMap { $0 } + [workingReview].compactMap { $0 } + pinnedReviews
        guard let r = open.first(where: { v == $0.headVersion || v == $0.baseVersion }) else { return nil }
        let side: ReviewSession.Side = v == r.baseVersion && v != r.headVersion ? .old : .new
        if let d = r.cachedDocument(loc.path, side: side) { return d }
        return await r.document(loc.path, side: side)
    }
}
