import AppKit
import SwiftUI

enum PaletteMode: Equatable { case files, commands, review }

struct PaletteItem: Identifiable {
    let id: String
    var title: String
    var subtitle: String?
    var detail: String?
    var icon: String
    var action: @MainActor () -> Void
}

/// ⌘K file switcher and ⇧⌘K command palette.
///
/// File mode prefixes: `@name` for symbols in the current file, `#name` for workspace symbols,
/// and `path:line` to jump to a line.
struct PaletteView: View {
    @Bindable var ws: Workspace
    let mode: PaletteMode
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @State private var selection = 0
    @State private var symbolResults: [PaletteItem] = []
    @State private var symbolTask: Task<Void, Never>?
    @FocusState private var focused: Bool
    /// The height of the result rows, so a short list makes a short palette.
    @State private var listHeight: CGFloat = 380

    private var query: String { ws.paletteQuery }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: mode == .files ? "doc.text.magnifyingglass" : "command").foregroundStyle(.secondary)
                TextField(mode == .files ? "Go to file   (@ symbol in file, # module::symbol, :line)" : "Run a command",
                          text: $ws.paletteQuery)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit(run)
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                    .onKeyPress(.escape) { ws.palette = nil; return .handled }
                KeyCap(mode == .files ? "⌘K" : "⇧⌘K")
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            Divider()
            let list = items
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(list.indices, id: \.self) { i in
                            row(list[i], selected: i == selection)
                                .contentShape(Rectangle())
                                .onTapGesture { selection = i; run() }
                        }
                        if list.isEmpty {
                            Text(emptyText).font(.callout).foregroundStyle(.secondary).padding(.horizontal, 14).padding(.vertical, 8)
                        }
                    }
                    .padding(.vertical, 6)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                    .id(ws.paletteQuery + (mode == .files ? "f" : "c") + "\(symbolResults.count)")
                }
                .frame(height: min(listHeight, 380))
                .onChange(of: selection) { proxy.scrollTo(selection, anchor: .center) }
            }
        }
        .frame(width: 640)
        .floatingPanel()
        .onAppear {
            focused = true
            if mode == .files && query.hasPrefix("#") { searchWorkspaceSymbols() }
        }
        .onChange(of: ws.paletteQuery) {
            selection = 0
            if mode == .files && query.hasPrefix("#") { searchWorkspaceSymbols() }
        }
    }

    private var emptyText: String {
        if mode == .files && query.hasPrefix("#") {
            let q = String(query.dropFirst()).trimmingCharacters(in: .whitespaces)
            return q.isEmpty ? "Type a symbol or module::item" : "No matching symbols"
        }
        return "No matches"
    }

    @ViewBuilder
    private func row(_ item: PaletteItem, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.icon).font(.callout).frame(width: 18).foregroundStyle(selected ? .white : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1)
                if let s = item.subtitle {
                    Text(s).font(.caption).foregroundStyle(selected ? .white.opacity(0.8) : .secondary).lineLimit(1).truncationMode(.head)
                }
            }
            Spacer()
            if let d = item.detail { Text(d).font(.caption.monospaced()).foregroundStyle(selected ? .white.opacity(0.8) : .secondary) }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .foregroundStyle(selected ? .white : .primary)
        .selectedRow(selected)
    }

    private func move(_ d: Int) {
        let n = items.count
        guard n > 0 else { return }
        selection = (selection + d + n) % n
    }

    private func run() {
        let all = items
        guard selection < all.count else { return }
        let item = all[selection]
        ws.palette = nil
        item.action()
    }

    // MARK: Items

    private var items: [PaletteItem] {
        mode == .files ? fileItems : commandItems
    }

    private var fileItems: [PaletteItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.hasPrefix("@") { return fileSymbolItems(String(q.dropFirst())) }
        if q.hasPrefix("#") { return symbolResults }
        if q.hasPrefix(":"), let line = Int(q.dropFirst()), let d = ws.document {
            return [PaletteItem(id: "line", title: "Go to line \(line)", subtitle: d.path, icon: "arrow.right.to.line") { [ws] in
                ws.open(CodeLocation(path: d.path, range: SourceRange(line: max(0, line - 1))), reason: .browse)
            }]
        }
        var path = q
        var line: Int?
        if let colon = q.lastIndex(of: ":"), let n = Int(q[q.index(after: colon)...]) {
            path = String(q[..<colon]); line = n
        }
        let candidates: [String]
        if path.isEmpty {
            candidates = ws.recentFiles + ws.allFiles.prefix(200).filter { !ws.recentFiles.contains($0) }
        } else {
            let lower = path.lowercased()
            var scored: [(String, Int)] = []
            scored.reserveCapacity(256)
            for p in ws.allFiles {
                guard var s = Fuzzy.score(lower, p.lowercased()) else { continue }
                s += Fuzzy.caseBonus(path, p)
                if ws.recentFiles.contains(p) { s += 15 }
                scored.append((p, s))
            }
            candidates = scored.sorted { $0.1 > $1.1 }.prefix(80).map(\.0)
        }
        return candidates.prefix(80).map { p in
            PaletteItem(id: p, title: p.lastPathComponent, subtitle: p.deletingLastPathComponent,
                        detail: line.map { ":\($0)" } ?? (ws.recentFiles.contains(p) && path.isEmpty ? "recent" : nil),
                        icon: icon(for: p)) { [ws] in
                ws.open(CodeLocation(path: p, range: SourceRange(line: max(0, (line ?? 1) - 1))), reason: .browse)
            }
        }
    }

    private func fileSymbolItems(_ q: String) -> [PaletteItem] {
        guard let d = ws.document else { return [] }
        let lower = q.lowercased()
        return d.syntax.flatOutline
            .compactMap { item -> (OutlineItem, Int)? in
                guard let s = Fuzzy.score(lower, item.qualifiedName.lowercased()) else { return nil }
                return (item, s)
            }
            .sorted { lower.isEmpty ? $0.0.range.start < $1.0.range.start : $0.1 > $1.1 }
            .prefix(100)
            .map { item, _ in
                PaletteItem(id: item.id.uuidString, title: item.kind == .impl ? item.detail : item.qualifiedName, subtitle: item.kind.label,
                            detail: "\(item.nameRange.start.line + 1)", icon: "function") { [ws] in
                    ws.open(CodeLocation(path: d.path, range: item.nameRange), reason: .browse)
                }
            }
    }

    private func searchWorkspaceSymbols() {
        symbolTask?.cancel()
        let q = String(query.dropFirst()).trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { symbolResults = []; return }
        symbolTask = Task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            let found = await ws.searchWorkspaceSymbols(q)
            guard !Task.isCancelled else { return }
            symbolResults = found.map { hit in
                let detail = hit.container ?? (hit.source.precision < 5 ? hit.source.label : nil)
                return PaletteItem(id: hit.id, title: hit.name,
                                   subtitle: "\(hit.location.path):\(hit.location.displayLine)",
                                   detail: detail, icon: "number") { [ws] in
                    ws.open(hit.location, edge: .manual, source: hit.source)
                }
            }
        }
    }

    private func icon(for p: String) -> String {
        switch p.pathExtension {
        case "rs": "doc.text"
        case "toml", "lock": "gearshape"
        case "md": "doc.richtext"
        default: "doc"
        }
    }

    private var commandItems: [PaletteItem] {
        let all = PaletteCommands.all(ws: ws, model: model, openSettings: { openSettings() })
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all }
        return all.compactMap { c -> (PaletteItem, Int)? in
            if let s = Fuzzy.score(q, c.title.lowercased()) { return (c, s + 20) }
            // Subtitles help ("jj new", "rust-analyzer"), but paths would match almost anything.
            if let sub = c.subtitle, !sub.hasPrefix("/"), let s = Fuzzy.score(q, sub.lowercased()) { return (c, s) }
            return nil
        }
        .sorted { $0.1 > $1.1 }
        .map(\.0)
    }
}

/// Every action reachable from the command palette.
@MainActor
enum PaletteCommands {
    static func all(ws: Workspace, model: AppModel, openSettings: @escaping @MainActor () -> Void) -> [PaletteItem] {
        var c: [PaletteItem] = []
        func add(_ title: String, _ subtitle: String? = nil, _ shortcut: String? = nil, icon: String = "command",
                 when: Bool = true, _ action: @escaping @MainActor () -> Void) {
            guard when else { return }
            c.append(PaletteItem(id: title, title: title, subtitle: subtitle, detail: shortcut, icon: icon, action: action))
        }
        let hasReview = ws.review != nil

        add("Go to File…", nil, "⌘K", icon: "doc.text.magnifyingglass") { ws.palette = .files }
        add("Go to Symbol in Workspace…", "search #item or #module::item", icon: "number") {
            ws.palette = .files
            ws.paletteQuery = "#"
        }
        add("Go Back", nil, "⌘[", icon: "chevron.left", when: !ws.backStack.isEmpty) { ws.goBack() }
        add("Go Forward", nil, "⌘]", icon: "chevron.right", when: !ws.forwardStack.isEmpty) { ws.goForward() }
        add("Keep Trail as Code Path", "The places Back would return to, as a new code path", icon: "point.topleft.down.to.point.bottomright.curvepath",
            when: !ws.backStack.isEmpty) { ws.keepTrailAsCodePath() }
        add("Go to Definition", nil, "⇧⌘D", icon: "arrow.right.circle", when: ws.cursor != nil) {
            if let p = ws.cursor { ws.goToDefinition(at: p) }
        }
        add("Peek Definition", "in a drawer under the editor", "⌥⇧⌘D", icon: "eye", when: ws.cursor != nil) {
            if let p = ws.cursor { ws.peekDefinition(at: p) }
        }
        add("Close Peek", nil, "Esc", icon: "eye.slash", when: ws.peek != nil) { ws.closePeek() }
        add("Show Files", icon: "folder") { ws.sidebarTab = .files }
        if ws.document?.language == .markdown {
            add(ws.showsMarkdownPreview ? "Show Markdown Source" : "Show Markdown Preview", nil, "⇧⌘M", icon: "doc.richtext") {
                ws.setMarkdownPreview(!ws.showsMarkdownPreview)
            }
        }
        add("Reveal Open File in Files", icon: "scope", when: ws.document != nil) { ws.sidebarTab = .files; ws.revealInTreePending = true }
        add("Show Search", nil, "⇧⌘F", icon: "magnifyingglass") { ws.findInRepository() }
        add("Show History", icon: "arrow.triangle.branch") { ws.sidebarTab = .scm }
        add("Show Getting Started", "A short guide to the main workflows", icon: "flashlight.on.fill") { Guide.shared.show() }
        add("Show Review", icon: "list.bullet.indent", when: hasReview) { ws.sidebarTab = .changes }

        // Review
        add("Open Review…", "a change id, revset, range, ref or pull request", "⌃⌘R", icon: "arrow.triangle.pull", when: ws.vcs.kind != .none) {
            ws.palette = .review
        }
        if ws.vcs.kind == .jj {
            add("Review Working Copy", "jj @- → @", icon: "arrow.triangle.pull") { ws.startReview(.jj(from: "@-", to: "@")) }
            add("Review Stack Since trunk()", "jj trunk() → @", icon: "square.stack") { ws.startReview(.jj(from: "trunk()", to: "@")) }
        }
        if ws.vcs.hasGit {
            add("Review Uncommitted Git Changes", "HEAD → working tree", icon: "doc.badge.ellipsis") { ws.startReview(.git(base: "HEAD", head: nil)) }
            add("Review GitHub Pull Request…", "list open PRs", icon: "arrow.triangle.pull") { ws.sidebarTab = .scm; ws.scmSection = .pullRequests }
        }
        add("Review Overview", "the review's front page: description, commits, tiers and groups", icon: "doc.text.image", when: hasReview) {
            ws.showReviewOverview()
        }
        if let r = ws.review {
            let selected = r.allHunks.first { $0.id == ws.selectedHunkID }
            if ws.reviewPage?.hasCards == true {
                add("Open Hunk in Its File", "leave the page of cards", "↩", icon: "doc.text", when: selected != nil) { if let selected { ws.openInFile(selected) } }
            } else if let selected, let page = r.page(holding: selected) {
                add(page == .lowSignal ? "Show Low Signal Page" : "Show Group Page", "the hunk's group as one scroll of excerpts", "G", icon: "rectangle.grid.1x2") {
                    ws.showCards(page, at: selected)
                }
            }
            add("Show Low Signal Page", "docs, tests and mechanical hunks as one scroll of excerpts", icon: "rectangle.grid.1x2",
                when: ws.reviewPage != .lowSignal && selected.map { !r.tier(of: $0).isLowSignal } ?? true && !r.lowSignalHunks.isEmpty) {
                ws.showCards(.lowSignal)
            }
        }
        add("Triage Review with Claude", ws.review?.title, icon: "sparkles", when: hasReview) {
            if let r = ws.review { Task { await r.triageWithClaude() } }
        }
        add("Next Hunk", nil, "⌘J", icon: "chevron.down", when: hasReview) { ReviewNav.next(ws) }
        add("Previous Hunk", nil, "⇧⌘J", icon: "chevron.up", when: hasReview) { ReviewNav.previous(ws) }
        add("Mark Hunk Viewed", nil, "⇧⌘V", icon: "checkmark.circle", when: hasReview && ws.selectedHunkID != nil) {
            if let id = ws.selectedHunkID { ws.review?.toggleViewed(id); ReviewNav.next(ws) }
        }
        add(ws.diffShown ? "Hide Diff" : "Show Diff", ws.diffShown ? "show the file without the review's diff" : "in \(ws.diffMode.rawValue) mode", "⌥⌘P",
            icon: "rectangle.split.2x1", when: hasReview) { ws.toggleDiff() }
        for m in DiffMode.allCases {
            let current = m == .off ? !ws.diffShown : ws.diffShown && ws.diffMode == m
            add("Diff: \(m.rawValue)", m == .off ? "the file without the review's diff" : m == .inline ? "the other version's lines in place" : "old and new side by side",
                icon: "rectangle.split.2x1", when: hasReview && !current) { ws.setDiffMode(m) }
        }
        for v in ws.versionInfo?.versions ?? [] where !v.current {
            add("Show Version: \(v.label)", v.detail, icon: "clock.arrow.circlepath") { v.open() }
        }
        add("Submit GitHub Review…", "\(ws.review?.pendingForCurrentPR.count ?? 0) pending comments", icon: "paperplane",
            when: ws.review?.pullRequest != nil) { ws.showSubmitReview = true }
        add("Copy Review Notes as Markdown", "\(ws.review?.activePendingComments.count ?? 0) notes", icon: "doc.on.doc",
            when: !(ws.review?.activePendingComments.isEmpty ?? true)) { ws.copyReviewNotesMarkdown() }

        // Code paths
        add("Add Location to Code Path", nil, "⇧⌘T", icon: "plus", when: ws.document != nil) { ws.addCurrentToTrace() }
        add("New Code Path", icon: "point.topleft.down.to.point.bottomright.curvepath") { ws.newCodePath(fromCursor: false) }
        add("New Code Path from Cursor", icon: "point.topleft.down.to.point.bottomright.curvepath", when: ws.document != nil) {
            ws.newCodePath(fromCursor: true)
        }
        add("Next Code Path Step", nil, "⌥⌘↓", icon: "chevron.down", when: ws.traces.active != nil) { ws.playStep((ws.traces.currentStep ?? -1) + 1) }
        add("Previous Code Path Step", nil, "⌥⌘↑", icon: "chevron.up", when: ws.traces.active != nil) { ws.playStep((ws.traces.currentStep ?? 1) - 1) }
        add("Import Code Path from Clipboard", "title, then file:symbol:note lines", icon: "square.and.arrow.down") {
            ws.importCodePath(NSPasteboard.general.string(forType: .string) ?? "")
        }
        add("Copy Code Path as Text", ws.traces.active?.title, icon: "doc.plaintext", when: ws.traces.active != nil) {
            if let t = ws.traces.active {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(t.plainText(), forType: .string)
            }
        }
        add("Copy Code Path as Markdown", ws.traces.active?.title, icon: "doc.on.doc", when: ws.traces.active != nil) {
            if let t = ws.traces.active {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(t.markdown(), forType: .string)
            }
        }
        for t in ws.traces.traces.prefix(20) {
            add("Open Code Path: \(t.title)", "\(t.steps.count) steps", icon: "list.number") {
                ws.traces.activeID = t.id
                ws.playStep(0)
            }
        }

        // Claude
        add("Ask Claude…", nil, "⌘L", icon: "sparkles") { ws.openAsk() }
        add("Focus Code View", nil, "⌃W L", icon: "text.cursor", when: ws.document != nil) {
            DispatchQueue.main.async { if let w = NSApp.keyWindow { PaneFocus.focusCodeView(w) } }
        }
        add("Focus Sidebar", nil, "⌃W H", icon: "sidebar.left") {
            DispatchQueue.main.async { if let w = NSApp.keyWindow { PaneFocus.focusSidebar(w) } }
        }
        add("Focus Inspector", nil, nil, icon: "sidebar.right", when: ws.showInspector) {
            DispatchQueue.main.async { if let w = NSApp.keyWindow { PaneFocus.focusInspector(w) } }
        }
        add("Fold Function", nil, "⌥⌘←", icon: "chevron.right", when: ws.document != nil) { ws.setFold(true) }
        add("Unfold Function", nil, "⌥⌘→", icon: "chevron.down", when: ws.document != nil) { ws.setFold(false) }
        add("Fold All Functions", nil, "⇧⌥⌘←", icon: "rectangle.compress.vertical", when: ws.document != nil) { ws.foldAll(true) }
        add("Unfold All Functions", nil, "⇧⌥⌘→", icon: "rectangle.expand.vertical", when: ws.document != nil) { ws.foldAll(false) }
        add(Prefs.ignoreWhitespace ? "Show Whitespace Changes" : "Ignore Whitespace Changes", nil, nil, icon: "text.word.spacing") {
            Prefs.setIgnoreWhitespace(!Prefs.ignoreWhitespace)
        }
        add(Prefs.vim ? "Turn Off Vim Navigation" : "Turn On Vim Navigation", nil, nil, icon: "keyboard") {
            UserDefaults.standard.set(!Prefs.vim, forKey: Prefs.Key.vim)
            ws.vimStatus = nil
        }
        if ws.activeReviewKey != nil {
            add("Close Review, Back to Working Copy", ws.review?.shortLabel, "⌥⌘W", icon: "xmark.circle") { ws.closeActiveReview() }
        }
        if let r = ws.review, !r.rangeCommits.isEmpty {
            add("Next Commit in Review", r.selectedCommitInfo?.title, nil, icon: "chevron.right") { r.stepCommit(1) }
            add("Previous Commit in Review", nil, nil, icon: "chevron.left") { r.stepCommit(-1) }
            add("Review All Commits Together", "\(r.rangeCommits.count) commits", nil, icon: "list.number") { r.selectCommit(nil) }
        }
        add("New Review Rule from Description…", nil, nil, icon: "wand.and.stars") { ws.showRuleWriter = true }

        // Navigation aids
        add("Toggle Mark", "Keep the cursor line in the Marks path, or take it out", "⇧⌘B", icon: "bookmark", when: ws.document != nil) { ws.toggleMark() }
        add("Show Marks", nil, icon: "bookmark", when: ws.traces.marks != nil) { ws.showMarks() }
        add("Show Outline", "The items in this file", icon: "list.bullet.indent", when: ws.document?.syntax.outline.isEmpty == false) { ws.showOutline = true }
        add("Show Problems", "cargo clippy's diagnostics", icon: "exclamationmark.triangle") { ws.showProblems = true }
        add("Show Review Threads", "The pull request's threads in the review list", icon: "bubble.left.and.bubble.right",
            when: ws.review?.pullRequest != nil) { ws.review?.listMode = .threads; ws.sidebarTab = .changes }
        add("Show Context", "The inspector's Context tab", icon: "sidebar.right") { ws.inspectorPane = .context; ws.showInspector = true }
        add("Show Code Paths", "The inspector's Paths tab", icon: "point.topleft.down.to.point.bottomright.curvepath") { ws.inspectorPane = .paths; ws.showInspector = true }
        add("Copy File Path", ws.document?.path, icon: "doc.on.clipboard", when: ws.document != nil) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("\(ws.document!.path):\((ws.cursor?.line ?? 0) + 1)", forType: .string)
        }
        add("Copy GitHub Link", "permalink to the current line", icon: "link", when: ws.document != nil && ws.vcs.hasGit) {
            Task {
                if let url = await ws.github.permalink(path: ws.document!.path, line: (ws.cursor?.line ?? 0) + 1) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url, forType: .string)
                    ws.statusMessage = "Copied \(url)"
                } else {
                    ws.statusMessage = "No GitHub remote found"
                }
            }
        }
        add("Open on GitHub", icon: "safari", when: ws.document != nil && ws.vcs.hasGit) {
            Task {
                if let url = await ws.github.permalink(path: ws.document!.path, line: (ws.cursor?.line ?? 0) + 1), let u = URL(string: url) {
                    NSWorkspace.shared.open(u)
                }
            }
        }
        add("Reveal File in Finder", icon: "folder", when: ws.document != nil) {
            NSWorkspace.shared.activateFileViewerSelecting([ws.docs.url(for: ws.document!.path)])
        }
        add("Open in External Editor", ws.document?.path, "⇧⌘E", icon: "square.and.pencil", when: ws.document != nil) {
            ws.openInExternalEditor()
        }
        add(ws.showInspector ? "Hide Inspector" : "Show Inspector", nil, "⌥⌘I", icon: "sidebar.right") {
            ws.showInspector.toggle()
        }
        add(ws.showSidebar ? "Hide Sidebar" : "Show Sidebar", nil, "⌥⌘S", icon: "sidebar.left") {
            ws.showSidebar.toggle()
        }
        add("Zoom In", "Increase editor font size", "⌘+", icon: "plus.magnifyingglass") { Prefs.adjustFontSize(by: 1) }
        add("Zoom Out", "Decrease editor font size", "⌘-", icon: "minus.magnifyingglass") { Prefs.adjustFontSize(by: -1) }
        add("Actual Size", "Reset editor font size to 13 pt", "⌘0", icon: "textformat.size") { Prefs.resetFontSize() }

        // Tools
        add("Run cargo clippy", ws.clippy.scope, icon: "stethoscope") { ws.clippy.run() }
        add("Generate SCIP Index", "rust-analyzer scip", icon: "archivebox") { ws.scip.generate(revision: ws.vcs.revision, sourceFiles: ws.allFiles) }
        add("Restart \(ws.activeServer.spec.name)", ws.activeServer.status.label, icon: "arrow.clockwise") { ws.activeServer.restart() }
        add(ws.showTests ? "Hide Tests in File Tree" : "Show Tests in File Tree", icon: "testtube.2") { ws.showTests.toggle() }
        add(ws.sourceOnly ? "Show All Files in Tree" : "Show Source Files Only", icon: "line.3.horizontal.decrease.circle") { ws.sourceOnly.toggle() }

        if ws.worktrees.checkouts.count > 1 {
            add("Switch Worktree…", ws.worktrees.current.map { $0.kind == .main ? "main checkout of \(ws.worktrees.repositoryName)" : $0.name }, "⌃⌘W", icon: "square.stack") { ws.showWorktreeSwitcher = true }
        }

        // jj
        if ws.vcs.kind == .jj {
            add("jj: New Change", "jj new", icon: "plus.square") { Task { await ws.scm.run(["new"]) } }
            add("jj: Describe Working Copy…", icon: "text.cursor") { ws.sidebarTab = .scm; ws.scmSection = .changes; ws.scm.focusDescription = true }
            add("jj: Switch Bookmark…", ws.scm.position.map { "on \($0.base)" }, "⌃⌘B", icon: "arrow.triangle.branch") { ws.showBookmarkSwitcher = true }
            add("jj: Git Fetch", "jj git fetch", icon: "arrow.down.circle") { Task { await ws.scm.run(["git", "fetch"]) } }
            add("jj: Fetch All Remotes", "jj git fetch --all-remotes", icon: "arrow.down.circle") { Task { await ws.scm.fetchAllRemotes() } }
            add("jj: Undo Last Operation", "jj undo", icon: "arrow.uturn.backward") { Task { await ws.scm.run(["undo"]) } }
        }

        add("Open Repository…", nil, "⌘O", icon: "folder.badge.plus") { model.openPanel() }
        for r in model.recent.prefix(6) where r != ws.root.path {
            add("Open Recent: \(r.lastPathComponent)", r, icon: "clock") { model.open(URL(fileURLWithPath: r)) }
        }
        add("Edit My Review Rules", "~/Library/Application Support/Spelunk/review.rules", icon: "list.bullet.rectangle") { RulesFiles.openUserRules() }
        add("Edit Repository Review Rules", ".spelunk/review.rules", icon: "list.bullet.rectangle") { RulesFiles.openRepoRules(ws.root) }
        add("View Default Review Rules", icon: "list.bullet.rectangle") { RulesFiles.openDefaults() }
        add("Settings…", nil, "⌘,", icon: "gearshape") { openSettings() }
        add("Install Language Grammar…", "Settings › Languages", icon: "chevron.left.forwardslash.chevron.right") { openSettings() }
        return c
    }
}
