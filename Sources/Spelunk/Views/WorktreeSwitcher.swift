import AppKit
import SwiftUI

/// The toolbar's worktree button, shown when the repository has more than one checkout: the
/// linked worktree this window is on, or how many others there are and how many are being worked on.
struct WorktreeChip: View {
    @Bindable var ws: Workspace

    var body: some View {
        let wt = ws.worktrees
        Button { ws.showWorktreeSwitcher.toggle() } label: {
            Label(title(wt), systemImage: wt.isLinked ? "square.on.square.dashed" : "square.stack")
                .labelStyle(.titleAndIcon)
        }
        .help(help(wt))
        .popover(isPresented: $ws.showWorktreeSwitcher, arrowEdge: .bottom) { WorktreeSwitcher(ws: ws, worktrees: ws.worktrees) }
    }

    private func title(_ wt: WorktreeService) -> String {
        let active = wt.others.filter { $0.isActive() }.count
        if wt.isLinked, let c = wt.current {
            let n = c.name
            return n.count > 34 ? n.prefix(16) + "…" + n.suffix(16) : n
        }
        let n = wt.others.count
        return "\(n) worktree\(n == 1 ? "" : "s")" + (active > 0 ? " · \(active) active" : "")
    }

    private func help(_ wt: WorktreeService) -> String {
        if wt.isLinked, let c = wt.current { return "This window is the worktree \(c.name) of \(wt.repositoryName), at \(c.path). Switch worktree (⌃⌘W)" }
        return "Other checkouts of \(wt.repositoryName): git worktrees and jj workspaces. Switch worktree (⌃⌘W)"
    }
}

/// Lists the repository's checkouts. Return opens the highlighted one in its own window (or brings
/// that window forward); ⌥Return reviews its commits in this window; ⌘Return reveals it in Finder.
struct WorktreeSwitcher: View {
    @Bindable var ws: Workspace
    @Bindable var worktrees: WorktreeService
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var selection = 0
    @FocusState private var focused: Bool

    private var matches: [Checkout] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return worktrees.checkouts }
        return worktrees.checkouts.filter { ($0.name + " " + $0.path + " " + ($0.subject ?? "")).lowercased().contains(q) }
    }

    /// The first checkout other than this window's, where the list starts.
    private var firstOther: Int { matches.firstIndex { !Worktrees.samePath($0.path, ws.root.path) } ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.horizontal, 14).padding(.vertical, 12)
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Switch to worktree", text: $query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { act(.open) }
                    .onKeyPress(.downArrow) { selection = min(selection + 1, max(matches.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { selection = max(selection - 1, 0); return .handled }
                    .onKeyPress(.return, phases: .down) { press in
                        if press.modifiers.contains(.option) { act(.review); return .handled }
                        if press.modifiers.contains(.command) { act(.reveal); return .handled }
                        return .ignored
                    }
                    .onChange(of: query) { selection = query.isEmpty ? firstOther : 0 }
                if worktrees.refreshing { ProgressView().controlSize(.mini) }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            Divider()
            list
            Divider()
            HStack(spacing: 10) {
                hint("↩", "open window")
                hint("⌥↩", "review its commits here")
                hint("⌘↩", "reveal in Finder")
            }
            .padding(.horizontal, 14).padding(.vertical, 7)
        }
        .frame(width: 520)
        .onAppear {
            focused = true
            selection = firstOther
        }
        .onChange(of: worktrees.loaded) { if worktrees.loaded, query.isEmpty { selection = firstOther } }
        .task {
            // Refreshed while shown, so an agent's commits and edits appear as they happen.
            while !Task.isCancelled {
                await worktrees.refresh(vcs: ws.vcs.kind)
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text("This window is").foregroundStyle(.secondary)
                Text(worktrees.current.map { $0.kind == .main ? "the main checkout" : $0.name } ?? ws.name).fontWeight(.semibold)
                Text("of \(worktrees.repositoryName)").foregroundStyle(.secondary)
            }
            Text(ws.root.path).font(.caption).foregroundStyle(.tertiary).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
        }
        .font(.callout)
    }

    private static let rowHeight: CGFloat = 46
    private static let visibleRows = 8

    private var list: some View {
        let items = matches
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(items.indices, id: \.self) { i in
                        row(items[i], selected: i == selection)
                            .id(i)
                            .contentShape(Rectangle())
                            .onTapGesture { selection = i; act(.open) }
                            .contextMenu { menu(items[i]) }
                    }
                    if items.isEmpty {
                        Text(worktrees.loaded ? (worktrees.checkouts.isEmpty ? "No checkouts found" : "No worktree matches") : "Loading…")
                            .font(.callout).foregroundStyle(.secondary)
                            .padding(.horizontal, 8).frame(height: Self.rowHeight)
                    }
                }
                .padding(6)
            }
            .frame(height: CGFloat(min(max(items.count, 1), Self.visibleRows)) * Self.rowHeight + 12)
            .onChange(of: selection) { proxy.scrollTo(selection) }
        }
    }

    private func row(_ c: Checkout, selected: Bool) -> some View {
        let here = Worktrees.samePath(c.path, ws.root.path)
        let secondary = selected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if c.isActive() {
                    Circle().fill(selected ? Color.white : Tint.positive).frame(width: 7, height: 7).help("Changed in the last two minutes")
                }
                Text(c.name).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                if c.kind == .main { Tag("main", tint: selected ? .white : Tint.info) }
                if c.kind == .jjWorkspace || (c.workspace != nil && c.workspace != "default") { Tag("jj workspace", tint: selected ? .white : Tint.changeID) }
                if here { Tag("this window", tint: selected ? .white : Tint.positive) }
                else if model.windows[c.path] != nil { Tag("open", tint: selected ? .white : .secondary) }
                if c.locked { Tag("locked", tint: selected ? .white : Tint.caution) }
                if c.missing { Tag("missing", tint: selected ? .white : Tint.negative) }
                Spacer(minLength: 4)
                if let h = c.head { Text(h.prefix(8)).font(.codeCaption).foregroundStyle(selected ? .white : Tint.changeID) }
                if let a = Worktrees.activityLabel(c.lastActivity) {
                    Text(a).font(.caption).foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.tertiary)).lineLimit(1).fixedSize()
                }
            }
            HStack(spacing: 6) {
                Text(c.missing ? c.path : (c.subject?.nilIfEmpty ?? "(no description)")).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                Text(verbatim: counts(c, here: here)).lineLimit(1).fixedSize()
            }
            .font(.caption).foregroundStyle(secondary)
        }
        .padding(.horizontal, 8)
        .frame(height: Self.rowHeight)
        .foregroundStyle(selected ? .white : .primary)
        .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
        .help(c.path)
    }

    /// "3 commits not here · 5 uncommitted".
    private func counts(_ c: Checkout, here: Bool) -> String {
        var parts: [String] = []
        if !here, let a = c.ahead, a > 0 { parts.append("\(a) commit\(a == 1 ? "" : "s") not here") }
        if let u = c.uncommitted, u > 0 {
            parts.append(c.countsWorkingCopyCommit ? "\(u) file\(u == 1 ? "" : "s") in @" : "\(u) uncommitted")
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func menu(_ c: Checkout) -> some View {
        Button(Worktrees.samePath(c.path, ws.root.path) ? "This Window" : "Open in Its Window") { open(c) }
            .disabled(c.missing || Worktrees.samePath(c.path, ws.root.path))
        Button("Review Its Commits Here") { review(c) }.disabled((c.ahead ?? 0) == 0)
        Divider()
        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: c.path)]) }.disabled(c.missing)
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(c.path, forType: .string)
        }
    }

    private func hint(_ key: String, _ text: String) -> some View {
        HStack(spacing: 4) { KeyCap(key); Text(text) }
            .font(.caption).foregroundStyle(.secondary)
    }

    private enum Action { case open, review, reveal }

    private func act(_ a: Action) {
        let items = matches
        guard items.indices.contains(selection) else { return }
        let c = items[selection]
        switch a {
        case .open: open(c)
        case .review: review(c)
        case .reveal:
            guard !c.missing else { return }
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: c.path)])
        }
    }

    private func open(_ c: Checkout) {
        guard !c.missing else { return }
        ws.showWorktreeSwitcher = false
        if Worktrees.samePath(c.path, ws.root.path) { return }
        model.open(URL(fileURLWithPath: c.path))
    }

    private func review(_ c: Checkout) {
        guard (c.ahead ?? 0) > 0 else {
            ws.statusMessage = "\(c.name) has no commits that this checkout lacks"
            return
        }
        ws.showWorktreeSwitcher = false
        Task { await ws.reviewWorktree(c) }
    }
}

extension Workspace {
    /// Opens a review of a checkout's commits that this one lacks.
    func reviewWorktree(_ c: Checkout) async {
        guard let t = await worktrees.reviewTarget(for: c, vcs: vcs.kind) else {
            statusMessage = "\(c.name) has no commits that this checkout lacks"
            return
        }
        startReview(t)
        statusMessage = "Reviewing \(c.name)'s \(c.ahead ?? 0) commit\(c.ahead == 1 ? "" : "s")"
    }
}
