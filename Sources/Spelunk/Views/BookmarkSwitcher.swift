import SwiftUI

/// The toolbar's jj bookmark button: the bookmark `@` was started from and how far behind its newest
/// copy `@` is. It opens the switcher.
struct BookmarkChip: View {
    @Bindable var ws: Workspace

    var body: some View {
        Button { ws.showBookmarkSwitcher.toggle() } label: {
            Label(title, systemImage: "arrow.triangle.branch").labelStyle(.titleAndIcon)
        }
        .help(help)
        .popover(isPresented: $ws.showBookmarkSwitcher, arrowEdge: .bottom) { BookmarkSwitcher(ws: ws, scm: ws.scm) }
    }

    private var title: String {
        guard let p = ws.scm.position else { return "No bookmark" }
        let name = p.base.count > 34 ? p.base.prefix(16) + "…" + p.base.suffix(16) : p.base
        return name + (p.behind > 0 ? " · \(Self.count(p.behind)) behind" : "")
    }

    private var help: String {
        guard let p = ws.scm.position else { return "Switch jj bookmark (⌃⌘B)" }
        var s = "@ is on \(p.base)"
        if p.ahead > 0 { s += " with \(p.ahead) change\(p.ahead == 1 ? "" : "s") of its own" }
        if p.behind > 0, let l = p.latest { s += "; \(l.label) is \(Self.count(p.behind)) commit\(p.behind == 1 ? "" : "s") ahead" }
        return s + ". Switch jj bookmark (⌃⌘B)"
    }

    static func count(_ n: Int) -> String { n >= 1000 ? "999+" : String(n) }
}

/// Lists the repository's bookmarks, local and remote, to start a new change on one. Return switches
/// to the highlighted bookmark; a remote bookmark is fetched from its remote first.
struct BookmarkSwitcher: View {
    @Bindable var ws: Workspace
    @Bindable var scm: SCMService
    @State private var query = ""
    @State private var selection = 0
    @FocusState private var focused: Bool

    /// Local bookmarks, then remote ones; within each, names that start with the query come first.
    private var matches: [BookmarkRef] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let hits = q.isEmpty ? scm.bookmarkRefs : scm.bookmarkRefs.filter { $0.label.lowercased().contains(q) }
        let ordered = q.isEmpty ? hits : hits.filter { $0.name.lowercased().hasPrefix(q) } + hits.filter { !$0.name.lowercased().hasPrefix(q) }
        return ordered.filter { $0.remote == nil } + ordered.filter { $0.remote != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            status.padding(.horizontal, 14).padding(.vertical, 12)
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Switch to bookmark", text: $query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { if matches.indices.contains(selection) { switchTo(matches[selection]) } }
                    .onKeyPress(.downArrow) { selection = min(selection + 1, max(matches.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { selection = max(selection - 1, 0); return .handled }
                    .onChange(of: query) { selection = 0 }
                Button { Task { await scm.fetchAllRemotes() } } label: { Label("Fetch", systemImage: "arrow.down.circle") }
                    .help("jj git fetch --all-remotes")
                    .controlSize(.small)
                    .disabled(scm.busy != nil)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            if let busy = scm.busy {
                HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(busy) }
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14).padding(.bottom, 8)
            } else if let e = scm.lastError {
                Text(e).font(.caption).foregroundStyle(Tint.negative).lineLimit(4).textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.bottom, 8)
            }
            Divider()
            list
        }
        .frame(width: 460)
        .onAppear { focused = true; scm.lastError = nil }
        .task { await scm.refreshPosition(kind: ws.vcs.kind) }
    }

    @ViewBuilder
    private var status: some View {
        if let p = scm.position {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text("@ is on").foregroundStyle(.secondary)
                    Text(p.base).fontWeight(.semibold).textSelection(.enabled)
                    if p.ahead > 0 {
                        Text(verbatim: "+ \(p.ahead) change\(p.ahead == 1 ? "" : "s")").foregroundStyle(.secondary)
                    }
                }
                if let l = p.latest {
                    if p.behind == 0 {
                        statusLine("Up to date with \(l.label) as of the last fetch", icon: "checkmark.circle.fill", tint: Tint.positive)
                    } else {
                        statusLine("\(l.label) is \(BookmarkChip.count(p.behind)) commit\(p.behind == 1 ? "" : "s") ahead of @", icon: "arrow.down.circle.fill", tint: Tint.caution)
                        HStack(spacing: 6) {
                            Button("New Change on \(l.label)") { switchTo(l) }
                                .help("jj new \(l.label)" + (p.ahead > 0 ? "; your changes stay where they are" : ""))
                            if p.ahead > 0 {
                                Button("Rebase onto It") { Task { await scm.rebaseOnto(l) } }
                                    .help("jj rebase -b @ -d \(l.label): moves your \(p.ahead) change\(p.ahead == 1 ? "" : "s") onto it")
                            }
                        }
                        .controlSize(.small).disabled(scm.busy != nil)
                    }
                }
            }
            .font(.callout)
        } else {
            Text("No bookmark is an ancestor of @").font(.callout).foregroundStyle(.secondary)
        }
    }

    /// The state of `@` against the bookmark's newest copy: a tinted icon and a plain sentence.
    private func statusLine(_ text: String, icon: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(verbatim: text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
    }

    private static let rowHeight: CGFloat = 44
    private static let headerHeight: CGFloat = 24
    private static let visibleRows = 8

    private var list: some View {
        let refs = matches
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(refs.indices, id: \.self) { i in
                        if i == 0 || (refs[i].remote != nil) != (refs[i - 1].remote != nil) {
                            Text(refs[i].remote == nil ? "Local" : "Remote")
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 8).frame(height: Self.headerHeight, alignment: .bottom)
                        }
                        row(refs[i], selected: i == selection)
                            .id(i)
                            .contentShape(Rectangle())
                            .onTapGesture { switchTo(refs[i]) }
                    }
                    if refs.isEmpty {
                        Text(scm.bookmarkRefs.isEmpty ? "No bookmarks" : "No bookmark matches").font(.callout).foregroundStyle(.secondary)
                            .padding(.horizontal, 8).frame(height: Self.rowHeight)
                    }
                }
                .padding(6)
            }
            .frame(height: CGFloat(min(max(refs.count, 1), Self.visibleRows)) * Self.rowHeight
                   + CGFloat(Set(refs.map { $0.remote == nil }).count) * Self.headerHeight + 12)
            .onChange(of: selection) { proxy.scrollTo(selection) }
        }
    }

    private func row(_ b: BookmarkRef, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(b.name).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                if let r = b.remote {
                    Tag(r, tint: selected ? .white : Tint.info)
                }
                if b.label == scm.position?.base {
                    Tag("@ is here", tint: selected ? .white : Tint.positive)
                }
                Spacer(minLength: 4)
                Text(b.changeId).font(.codeCaption).foregroundStyle(selected ? .white : Tint.changeID)
                Text(b.ago.replacingOccurrences(of: " ago", with: "")).font(.caption).foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.tertiary)).lineLimit(1).fixedSize()
            }
            Text(b.description.isEmpty ? "(no description)" : b.description)
                .font(.caption).foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary)).lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(height: Self.rowHeight)
        .foregroundStyle(selected ? .white : .primary)
        .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
    }

    private func switchTo(_ b: BookmarkRef) {
        guard scm.busy == nil else { return }
        Task {
            await scm.switchTo(b)
            if scm.lastError == nil { ws.showBookmarkSwitcher = false; ws.statusMessage = "Started a new change on \(b.label)" }
        }
    }
}
