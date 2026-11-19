import AppKit
import SwiftUI

/// One row of the review picker.
struct ReviewPickerRow: Identifiable {
    /// What Return does.
    enum Open: Equatable {
        /// Shows a review that is already open; nil is the working copy.
        case activate(String?)
        case start(ReviewTarget)
        /// Reviews the commits of the checkout at this path that the window's checkout lacks.
        case worktree(String)
    }
    /// Where ⌘Return shows the row in the History tab.
    enum History: Equatable {
        case change(String)
        case pullRequests
    }
    /// The first column: a kind in words, or an identity in code type.
    enum Lead: Equatable {
        case kind(String)
        case change(String)
        case number(String)
    }

    var id: String
    var lead: Lead
    /// An identity shown in code type before the text.
    var name: String?
    var text: String
    var bookmarks: [String] = []
    var trailing: String?
    var busy = false
    var failed = false
    var open: Open?
    /// The review from this row's change up to `@`, for ⌥Return.
    var toWorkingCopy: ReviewTarget?
    var history: History?

    /// The text typing filters on.
    var haystack: String {
        var parts = [name ?? "", text] + bookmarks
        switch lead {
        case .kind(let k): parts.append(k)
        case .change(let c), .number(let c): parts.append(c)
        }
        return parts.joined(separator: " ").lowercased()
    }
}

struct ReviewPickerSection: Identifiable {
    var title: String
    var rows: [ReviewPickerRow]
    var id: String { title }
}

/// What the review picker lists: the reviews already open, the stack under the working copy,
/// other checkouts' commits, reviews opened before, pull requests waiting for review, and whatever
/// the typed text resolves to.
@MainActor @Observable
final class ReviewPickerModel {
    enum Typed: Equatable {
        case none
        case resolving(ReviewQuery)
        case done(ReviewQuery, ReviewResolveResult)
    }

    var typed: Typed = .none
    /// The changes between trunk and the working copy.
    var stack: [ReviewCandidate] = []
    /// The working copy's change and the ones under it, newest first.
    var ancestors: [ReviewCandidate] = []
    var recents: [RecentReview] = []
    var pullRequests: [GitHubService.PullRequestSummary] = []
    @ObservationIgnored private var resolveTask: Task<Void, Never>?
    /// Pull requests seen the last time the picker was open in each repository, shown until the
    /// list is fetched again.
    private static var knownPullRequests: [String: [GitHubService.PullRequestSummary]] = [:]

    static let ancestorsShown = 8
    static let pullRequestsShown = 6
    static let rangeCommitsShown = 12

    func load(_ ws: Workspace) async {
        recents = ReviewRecents.load(root: ws.root)
        Task { await ws.worktrees.refresh(vcs: ws.vcs.kind) }
        pullRequests = Self.knownPullRequests[ws.root.path] ?? []
        if ws.vcs.kind == .jj {
            if case .success(let commits) = await ReviewResolver.jjLog("ancestors(@, \(Self.ancestorsShown + 1))", root: ws.root) { ancestors = commits }
            if case .success(let commits) = await ReviewResolver.jjLog("trunk()..@", root: ws.root) { stack = commits }
        } else if ws.vcs.kind == .git {
            if case .success(let commits) = await ReviewResolver.gitLog(["-n", "\(Self.ancestorsShown)", "HEAD", "--"], root: ws.root) { ancestors = commits }
        }
        guard ws.vcs.hasGit, Shell.which("gh") != nil else { return }
        if let prs = try? await ws.github.listPullRequests(.reviewRequested, query: "") {
            pullRequests = prs
            Self.knownPullRequests[ws.root.path] = prs
        }
    }

    /// Resolves the typed text after a pause in typing; a later call replaces an earlier one.
    func resolve(_ text: String, ws: Workspace) {
        resolveTask?.cancel()
        let query = ReviewQuery.parse(text)
        guard query != .empty, ws.vcs.kind != .none else { typed = .none; return }
        typed = .resolving(query)
        let kind = ws.vcs.kind, root = ws.root
        let pause: UInt64 = { if case .pullRequest = query { return 350_000_000 } else { return 140_000_000 } }()
        resolveTask = Task {
            try? await Task.sleep(nanoseconds: pause)
            guard !Task.isCancelled else { return }
            let result = await ReviewResolver.resolve(query, vcs: kind, root: root)
            if !Task.isCancelled { typed = .done(query, result) }
        }
    }

    func sections(_ ws: Workspace, text: String) -> [ReviewPickerSection] {
        let jj = ws.vcs.kind == .jj
        var out: [ReviewPickerSection] = []
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()

        var typedRows: [ReviewPickerRow] = []
        var rangeRows: [ReviewPickerRow] = []
        switch typed {
        case .none: break
        case .resolving(let query):
            typedRows = [ReviewPickerRow(id: "typed", lead: .kind(Self.kind(of: query)), name: text.trimmingCharacters(in: .whitespaces),
                                         text: "resolving…", busy: true, open: query.directTarget(jj: jj).map { .start($0) })]
        case .done(let query, .failed(let why)):
            typedRows = [ReviewPickerRow(id: "typed", lead: .kind(Self.kind(of: query)), name: text.trimmingCharacters(in: .whitespaces),
                                         text: why, failed: true)]
        case .done(_, .resolved(let r)):
            var row = ReviewPickerRow(id: "typed", lead: .kind(r.kind), name: r.name, text: r.summary, open: .start(r.target))
            if case .githubPR = r.target { row.history = .pullRequests }
            if case .jj(_, let to) = r.target, r.commits.isEmpty, to != "@" {
                row.toWorkingCopy = .jj(from: to + "-", to: "@")
                row.history = .change(to)
            }
            typedRows = [row]
            if r.commits.count > 1 {
                rangeRows = r.commits.prefix(Self.rangeCommitsShown).map { changeRow($0, jj: jj, prefix: "range:") }
            }
        }
        if !typedRows.isEmpty { out.append(ReviewPickerSection(title: "Typed", rows: typedRows)) }
        if !rangeRows.isEmpty { out.append(ReviewPickerSection(title: "Changes in this range", rows: rangeRows)) }

        func add(_ title: String, _ rows: [ReviewPickerRow]) {
            let kept = q.isEmpty ? rows : rows.filter { $0.haystack.contains(q) }
            if !kept.isEmpty { out.append(ReviewPickerSection(title: title, rows: kept)) }
        }

        let open = [ws.workingReview].compactMap { $0 } + ws.pinnedReviews
        add("Open", open.enumerated().map { i, r in
            ReviewPickerRow(id: "open:" + r.target.key, lead: .kind(Self.kind(of: r)), name: Self.identity(of: r), text: Self.describe(r),
                            trailing: i < 9 ? "⌃\(i + 1)" : nil, open: .activate(r.tracksWorkingCopy ? nil : r.target.key))
        })

        add("Worktrees", ws.worktrees.others.filter { ($0.ahead ?? 0) > 0 }.map { c in
            let n = c.ahead ?? 0
            return ReviewPickerRow(id: "worktree:" + c.path, lead: .kind("Worktree"), name: c.name, text: c.subject?.nilIfEmpty ?? "(no description)",
                                   trailing: "\(n) commit\(n == 1 ? "" : "s")" + (c.isActive() ? " · active" : ""), open: .worktree(c.path))
        })

        var stackRows: [ReviewPickerRow] = []
        if jj, stack.count > 1 {
            stackRows.append(ReviewPickerRow(id: "stack", lead: .kind("Range"), name: "trunk()..@",
                                             text: ReviewResolver.changes(stack.count) + " · follows @",
                                             open: .start(.jj(from: "trunk()", to: "@"))))
        }
        if !jj, ws.vcs.kind == .git {
            stackRows.append(ReviewPickerRow(id: "uncommitted", lead: .kind("Uncommitted"), name: "HEAD", text: "to the working tree",
                                             open: .start(.git(base: "HEAD", head: nil))))
        }
        // An empty change with no description is a fresh working copy, which the Open section covers.
        let listed = ancestors.filter { !($0.isEmpty && $0.title == "(no description)") }
        stackRows += listed.prefix(Self.ancestorsShown).map { changeRow($0, jj: jj, prefix: "stack:") }
        add(jj ? "Changes under @" : "Recent commits", stackRows)

        let openTargets = Set(open.map(\.target))
        add("Recent", recents.filter { !openTargets.contains($0.target) && $0.target != .jj(from: "@-", to: "@") }.map { r in
            ReviewPickerRow(id: "recent:" + r.target.key, lead: .kind(Self.kind(of: r.target)), name: Self.identity(of: r.target), text: r.title,
                            trailing: Self.relative.localizedString(for: r.at, relativeTo: Date()), open: .start(r.target))
        })

        add("Pull requests · review requested", pullRequests.prefix(q.isEmpty ? Self.pullRequestsShown : 60).map { pr in
            ReviewPickerRow(id: "pr:\(pr.number)", lead: .number("#\(pr.number)"), text: pr.title + (pr.isDraft ? " · draft" : ""),
                            trailing: pr.author?.login, open: .start(.githubPR(pr.number)), history: .pullRequests)
        })
        return out
    }

    private func changeRow(_ c: ReviewCandidate, jj: Bool, prefix: String) -> ReviewPickerRow {
        ReviewPickerRow(id: prefix + c.id, lead: .change(c.id), text: c.title + (c.isEmpty ? " · empty" : ""), bookmarks: c.bookmarks,
                        trailing: c.age, open: .start(jj ? .jj(from: c.id + "-", to: c.id) : .git(base: c.id + "^", head: c.id)),
                        toWorkingCopy: jj ? .jj(from: c.id + "-", to: "@") : .git(base: c.id + "^", head: nil), history: .change(c.id))
    }

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    static func kind(of query: ReviewQuery) -> String {
        switch query {
        case .pullRequest: "Pull request"
        case .range: "Range"
        case .revision, .empty: "Revision"
        }
    }

    static func kind(of target: ReviewTarget) -> String {
        switch target {
        case .githubPR: return "Pull request"
        case .jj(let from, let to): return from == to + "-" ? "Change" : "Range"
        case .git(let base, let head): return head == nil ? "Uncommitted" : base == head! + "^" ? "Commit" : "Range"
        }
    }

    static func kind(of r: ReviewSession) -> String {
        if r.tracksWorkingCopy { return "Working copy" }
        if case .jj = r.target, r.rangeCommits.count > 1 { return "Range" }
        return kind(of: r.target)
    }

    static func identity(of target: ReviewTarget) -> String {
        switch target {
        case .githubPR(let n): return "#\(n)"
        case .jj(let from, let to): return from == to + "-" ? to : "\(from)..\(to)"
        case .git(let base, let head):
            guard let head else { return base }
            return base == head + "^" ? String(head.prefix(10)) : "\(base.prefix(10))..\(head.prefix(10))"
        }
    }

    static func identity(of r: ReviewSession) -> String {
        if r.tracksWorkingCopy { return r.changeID ?? "@" }
        if case .jj = r.target, r.rangeCommits.count <= 1, let id = r.changeID { return id }
        return identity(of: r.target)
    }

    /// The review's title, size and how much of it is viewed.
    static func describe(_ r: ReviewSession) -> String {
        var parts: [String] = []
        if r.showsParent { parts.append("@ is empty, showing its parent") }
        else if !r.title.isEmpty, r.title != r.target.label { parts.append(r.title) }
        switch r.state {
        case .ready:
            if r.files.isEmpty { parts.append("no changes") } else {
                parts.append("\(r.files.count) file\(r.files.count == 1 ? "" : "s") +\(r.addedCount) −\(r.removedCount)")
                let p = r.progress
                if p.total > 0 { parts.append("\(p.viewed)/\(p.total) reviewed") }
            }
        case .loading: parts.append("loading…")
        case .failed: parts.append("could not load")
        case .idle: break
        }
        return parts.joined(separator: " · ")
    }
}

/// The review picker (⌃⌘R): type a change id, a revset, a range `a..b`, a git ref, `#123` or a pull
/// request URL and press Return to review it. With nothing typed it lists what is open, the stack
/// under the working copy, recent reviews and pull requests waiting for review.
struct ReviewPaletteView: View {
    @Bindable var ws: Workspace
    @State private var model = ReviewPickerModel()
    @State private var selection = 0
    @FocusState private var focused: Bool
    @State private var listHeight: CGFloat = 420

    static let leadWidth: CGFloat = 92

    var body: some View {
        let sections = model.sections(ws, text: ws.paletteQuery)
        let rows = sections.flatMap(\.rows)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.pull").foregroundStyle(.secondary)
                TextField(ws.vcs.kind == .jj ? "Review a change id, revset, a..b, #123 or PR URL" : "Review a commit, ref, a..b, #123 or PR URL",
                          text: $ws.paletteQuery)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onKeyPress(.downArrow) { move(1, rows.count); return .handled }
                    .onKeyPress(.upArrow) { move(-1, rows.count); return .handled }
                    .onKeyPress(.escape) { ws.palette = nil; return .handled }
                    .onKeyPress(keys: [.return]) { press in
                        run(rows, alternate: press.modifiers.contains(.option), history: press.modifiers.contains(.command))
                        return .handled
                    }
                KeyCap("⌃⌘R")
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(sections) { section in
                            Text(section.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 3)
                            ForEach(section.rows) { r in
                                let i = rows.firstIndex { $0.id == r.id } ?? 0
                                row(r, selected: i == selection)
                                    .contentShape(Rectangle())
                                    .onTapGesture { selection = i; run(rows, alternate: false, history: false) }
                                    .id(r.id)
                            }
                        }
                        if rows.isEmpty {
                            Text(ws.vcs.kind == .none ? "This folder is not a jj or git repository" : "Nothing to review yet; type a revision")
                                .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 14).padding(.vertical, 8)
                        }
                    }
                    .padding(.bottom, 6)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                }
                .frame(height: min(listHeight, 420))
                .onChange(of: selection) { if rows.indices.contains(selection) { proxy.scrollTo(rows[selection].id) } }
            }
            Divider()
            HStack(spacing: 14) {
                if rows.indices.contains(selection), rows[selection].open != nil { hint("↩", "review") }
                else if rows.indices.contains(selection), rows[selection].failed { Text("Nothing to review for this text") }
                if rows.indices.contains(selection), rows[selection].toWorkingCopy != nil {
                    hint("⌥↩", ws.vcs.kind == .jj ? "review from here to @" : "review from here to the working tree")
                }
                if rows.indices.contains(selection), rows[selection].history != nil { hint("⌘↩", "show in History") }
                Spacer()
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 14).padding(.vertical, 7)
        }
        .frame(width: 640)
        .floatingPanel()
        .onAppear { focused = true }
        .task { await model.load(ws) }
        .onChange(of: ws.paletteQuery) {
            selection = 0
            model.resolve(ws.paletteQuery, ws: ws)
        }
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) { KeyCap(key); Text(label) }
    }

    @ViewBuilder
    private func row(_ r: ReviewPickerRow, selected: Bool) -> some View {
        let dim: Color = selected ? .white.opacity(0.8) : .secondary
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Group {
                switch r.lead {
                case .kind(let k): Text(k).foregroundStyle(dim)
                case .change(let c): Text(c).font(.codeName).foregroundStyle(selected ? .white : Tint.changeID)
                case .number(let n): Text(n).font(.codeName).foregroundStyle(selected ? .white : Tint.info)
                }
            }
            .lineLimit(1)
            .frame(width: Self.leadWidth, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let n = r.name, !n.isEmpty {
                    Text(n).font(.codeName).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                }
                if r.busy { ProgressView().controlSize(.mini) }
                Text(r.text).foregroundStyle(r.failed ? (selected ? Color.white : Tint.caution) : r.name == nil ? (selected ? .white : .primary) : dim)
                    .lineLimit(1).truncationMode(.tail)
                ForEach(r.bookmarks.prefix(2), id: \.self) { b in
                    Tag(b, tint: selected ? .white : Tint.info, mono: true).fixedSize()
                }
            }
            Spacer(minLength: 6)
            if let t = r.trailing { Text(t).font(.caption).foregroundStyle(dim).fixedSize() }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .foregroundStyle(selected ? .white : .primary)
        .selectedRow(selected)
    }

    private func move(_ d: Int, _ n: Int) {
        guard n > 0 else { return }
        selection = (selection + d + n) % n
    }

    private func run(_ rows: [ReviewPickerRow], alternate: Bool, history: Bool) {
        guard rows.indices.contains(selection) else { return }
        let r = rows[selection]
        if history {
            guard let h = r.history else { return }
            ws.palette = nil
            ws.sidebarTab = .scm
            switch h {
            case .pullRequests: ws.scmSection = .pullRequests
            case .change(let id):
                ws.scmSection = .changes
                if let c = ws.scm.rows.compactMap(\.change).first(where: { $0.changeId.hasPrefix(id) || $0.commitId.hasPrefix(id) || id.hasPrefix($0.rev) }) {
                    Task { await ws.scm.select(c) }
                } else {
                    ws.statusMessage = "\(id) is not in the History list"
                }
            }
            return
        }
        if alternate {
            guard let t = r.toWorkingCopy else { return }
            ws.palette = nil
            ws.startReview(t)
            return
        }
        guard let open = r.open else { return }
        ws.palette = nil
        switch open {
        case .activate(let key): ws.activateReview(key)
        case .start(let target): ws.startReview(target)
        case .worktree(let path):
            if let c = ws.worktrees.checkouts.first(where: { $0.path == path }) { Task { await ws.reviewWorktree(c) } }
        }
    }
}
