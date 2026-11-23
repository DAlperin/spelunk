import SwiftUI

/// A group's hunks, or the Low signal box's, as one scrolling column of excerpt cards. The review
/// list's selection picks the highlighted card and the page scrolls to it.
struct GroupPage: View {
    @Bindable var ws: Workspace
    @Bindable var review: ReviewSession
    let page: ReviewPage

    var body: some View {
        let cards = review.hunks(on: page)
        VStack(spacing: 0) {
            bar(cards)
            Divider()
            if cards.isEmpty {
                ContentUnavailableView {
                    Label("This group is no longer in the review", systemImage: "rectangle.grid.1x2")
                } description: {
                    Text("The change was reloaded and its hunks are grouped differently now.")
                } actions: {
                    Button("Review Overview") { ws.showReviewOverview() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(cards) { h in
                                ExcerptCard(ws: ws, review: review, hunk: h, selected: ws.selectedHunkID == h.id).id(h.id)
                            }
                        }
                        .padding(12)
                    }
                    .onAppear { if let id = ws.selectedHunkID { proxy.scrollTo(id, anchor: .top) } }
                    .onChange(of: ws.selectedHunkID) { _, id in
                        guard let id else { return }
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .top) }
                    }
                }
            }
        }
        .background(Color(nsColor: Theme.background))
    }

    private var title: String {
        if case .group(let id) = page { return review.listedGroup(id: id)?.group.title ?? "Group" }
        return "Low signal"
    }

    private func bar(_ cards: [Hunk]) -> some View {
        let viewed = cards.filter(review.isViewed).count
        return PageBar {
            Image(systemName: "rectangle.grid.1x2").foregroundStyle(.secondary)
            if page != .lowSignal { Text("Group").foregroundStyle(.secondary) }
            Text(title).fontWeight(.medium).truncationMode(.tail).layoutPriority(1)
            Text(verbatim: "\(cards.count) hunks · \(Set(cards.map(\.path)).count) files · \(viewed) viewed").foregroundStyle(.secondary)
            Spacer(minLength: 8)
            ViewThatFits(in: .horizontal) {
                keyHints(labels: true)
                keyHints(labels: false)
                EmptyView()
            }
            Button("Mark All Viewed") { review.markViewed(cards) }
                .controlSize(.small).disabled(viewed == cards.count).fixedSize()
                .help("Mark every hunk on this page viewed")
        }
    }

    private func keyHints(labels: Bool) -> some View {
        HStack(spacing: 4) {
            KeyCap("K"); KeyCap("J"); if labels { Text("card") }
            KeyCap("V"); if labels { Text("viewed") }
            KeyCap("↩"); if labels { Text("open in file") }
        }
        .font(.caption).foregroundStyle(.secondary).fixedSize()
    }
}

/// One hunk as a card: its file and enclosing item, its diff with the context lines the hunk
/// carries, and a viewed toggle. A click on the card opens the hunk in its file.
struct ExcerptCard: View {
    @Bindable var ws: Workspace
    @Bindable var review: ReviewSession
    let hunk: Hunk
    let selected: Bool
    /// Bumped once the two versions of the file are loaded, so their highlighting shows.
    @State private var documentsLoaded = 0

    private static let lineHeight: CGFloat = 17
    private static let headerHeight: CGFloat = 30

    var body: some View {
        let tier = review.tier(of: hunk)
        let viewed = review.isViewed(hunk)
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        Button { ws.openInFile(hunk) } label: {
            VStack(alignment: .leading, spacing: 0) {
                header(tier, viewed: viewed)
                Divider()
                code
            }
            .background(Color(nsColor: Theme.background))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help("Click to open this hunk in \(hunk.path.lastPathComponent)")
        .overlay(alignment: .topTrailing) {
            Button { review.toggleViewed(hunk) } label: { viewedLabel(viewed).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .frame(height: Self.headerHeight).padding(.trailing, 4)
                .help("Mark viewed (V on the selected card)")
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(selected ? tier.color : Color.secondary.opacity(0.25), lineWidth: selected ? 1.5 : 1))
        .opacity(viewed && !selected ? 0.6 : 1)
        .task(id: hunk.id) { await loadDocuments() }
    }

    private func viewedLabel(_ viewed: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: viewed ? "checkmark.circle.fill" : "circle")
            Text("Viewed")
        }
        .font(.caption).foregroundStyle(viewed ? Tint.positive : .secondary)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .fixedSize()
    }

    private func header(_ tier: ChangeTier, viewed: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: tier.glyph).font(.glyph).foregroundStyle(tier.color).help(tier.title)
            Text(review.analyses[hunk.id]?.enclosing ?? hunk.path.lastPathComponent)
                .font(.codeName).lineLimit(1).truncationMode(.middle).layoutPriority(1)
            Text(verbatim: review.location(of: hunk)).font(.codeCaption).foregroundStyle(.secondary).fixedSize()
            Text(verbatim: sizeText).font(.codeCaption).foregroundStyle(.secondary).fixedSize()
            if let t = review.triage(of: hunk) {
                Image(systemName: t.isQuick ? "sparkle" : "sparkles").font(.caption).foregroundStyle(Tint.claude)
            }
            Text(review.summary(of: hunk)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                .layoutPriority(-1)
            Spacer(minLength: 4)
            // Room for the viewed toggle, which sits over the header as a button of its own.
            viewedLabel(viewed).hidden()
        }
        .padding(.leading, 10).padding(.trailing, 4).frame(height: Self.headerHeight)
        .background((selected ? tier.color.opacity(0.1) : Color.secondary.opacity(0.07)))
    }

    private var sizeText: String {
        hunk.addedCount == 0 ? "−\(hunk.removedCount)" : hunk.removedCount == 0 ? "+\(hunk.addedCount)" : "+\(hunk.addedCount) −\(hunk.removedCount)"
    }

    private var code: some View {
        let _ = documentsLoaded
        let excerpt = HunkExcerpt(hunk)
        let inlineDiff = InlineDiff.forHunk(hunk)
        let file = review.file(for: hunk)
        let old = file.flatMap { review.cachedDocument($0.oldPath, side: .old) }
        let new = file.flatMap { review.cachedDocument($0.newPath, side: .new) }
        let font = Font(Theme.codeFont.withSize(12))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(excerpt.lines.enumerated()), id: \.offset) { _, l in
                let emphasis: [NSRange] = l.kind == .added ? (inlineDiff.added[l.line] ?? [])
                    : l.kind == .removed ? (inlineDiff.removed[l.line] ?? []) : []
                let emphasisColor: NSColor? = l.kind == .added ? Theme.addedEmphasis
                    : l.kind == .removed ? Theme.removedEmphasis : nil
                HStack(spacing: 0) {
                    Rectangle().fill(marker(l.kind)).frame(width: 3)
                    Text(verbatim: String(l.line + 1)).foregroundStyle(Color(nsColor: Theme.gutterText))
                        .frame(width: 44, alignment: .trailing)
                    Text(verbatim: l.kind == .added ? "+" : l.kind == .removed ? "−" : "").foregroundStyle(marker(l.kind))
                        .frame(width: 18)
                    Text(Self.highlighted(l, in: l.kind == .removed ? old : new, emphasis: emphasis, emphasisColor: emphasisColor)).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .frame(height: Self.lineHeight)
                .background(l.kind == .added ? Color(nsColor: Theme.added) : l.kind == .removed ? Color(nsColor: Theme.removed) : .clear)
            }
            if excerpt.hidden > 0 {
                Text(verbatim: "\(excerpt.hidden) more lines in this hunk · ↩ opens it in \(hunk.path.lastPathComponent)")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.leading, 65).frame(height: 24)
            }
        }
        .font(font)
        .padding(.vertical, 3)
    }

    private func marker(_ kind: DiffLineKind) -> Color {
        switch kind {
        case .added: Color(nsColor: Theme.addedMarker)
        case .removed: Color(nsColor: Theme.removedMarker)
        case .context: .clear
        }
    }

    /// The line in the editor's syntax colors, from the parse of the version it belongs to, with
    /// optional intra-line diff emphasis on changed character spans.
    static func highlighted(_ l: ExcerptLine, in doc: SourceDocument?, emphasis: [NSRange] = [], emphasisColor: NSColor? = nil) -> AttributedString {
        let ns = l.text as NSString
        func piece(_ range: NSRange, _ color: NSColor, bg: NSColor? = nil) -> AttributedString {
            var s = AttributedString(ns.substring(with: range).replacingOccurrences(of: "\t", with: "    "))
            s.foregroundColor = Color(nsColor: color)
            if let bg { s.backgroundColor = Color(nsColor: bg) }
            return s
        }
        func emit(_ range: NSRange, _ color: NSColor) -> AttributedString {
            guard let bg = emphasisColor, !emphasis.isEmpty else { return piece(range, color) }
            var out = AttributedString()
            var cur = range.location
            let end = NSMaxRange(range)
            for e in emphasis {
                let inter = NSIntersectionRange(NSRange(location: cur, length: max(0, end - cur)), e)
                if inter.length > 0 {
                    if inter.location > cur { out += piece(NSRange(location: cur, length: inter.location - cur), color) }
                    out += piece(inter, color, bg: bg)
                    cur = NSMaxRange(inter)
                }
            }
            if cur < end { out += piece(NSRange(location: cur, length: end - cur), color) }
            return out
        }
        guard let doc, l.line < doc.lines.lineCount, doc.lineText(l.line) == l.text else {
            return emit(NSRange(location: 0, length: ns.length), Theme.text)
        }
        var out = AttributedString()
        var at = 0
        for t in doc.lineTokens(l.line) where t.range.location >= at && NSMaxRange(t.range) <= ns.length {
            if t.range.location > at { out += emit(NSRange(location: at, length: t.range.location - at), Theme.text) }
            out += emit(t.range, Theme.color(t.kind))
            at = NSMaxRange(t.range)
        }
        if at < ns.length { out += emit(NSRange(location: at, length: ns.length - at), Theme.text) }
        return out
    }

    /// Loads the file's two versions when the review has not read them yet, as after a restore
    /// from its snapshot.
    private func loadDocuments() async {
        guard let f = review.file(for: hunk) else { return }
        var loaded = false
        if f.status != .added, review.cachedDocument(f.oldPath, side: .old) == nil { loaded = await review.document(f.oldPath, side: .old) != nil || loaded }
        if f.status != .deleted, review.cachedDocument(f.newPath, side: .new) == nil { loaded = await review.document(f.newPath, side: .new) != nil || loaded }
        if loaded { documentsLoaded += 1 }
    }
}
