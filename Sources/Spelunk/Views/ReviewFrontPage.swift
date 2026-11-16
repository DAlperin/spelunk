import SwiftUI

/// The page of the review that stands in the editor area.
struct ReviewPageView: View {
    @Bindable var ws: Workspace
    @Bindable var review: ReviewSession
    let page: ReviewPage

    var body: some View {
        switch page {
        case .overview: ReviewFrontPage(ws: ws, review: review)
        case .group, .lowSignal: GroupPage(ws: ws, review: review, page: page)
        }
    }
}

extension ReviewPage {
    /// The page's name in the status bar.
    var statusLabel: String {
        switch self {
        case .overview: "Review overview"
        case .group: "Group page"
        case .lowSignal: "Low signal page"
        }
    }
}

/// The bar above a review page, in the breadcrumb bar's place.
struct PageBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 6) { content }
            .font(.callout)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 28)
    }
}

/// A full-width row of a review page that acts on click and highlights under the pointer.
struct PageRow<Label: View>: View {
    var selected = false
    let action: () -> Void
    @ViewBuilder var label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label
                .padding(.horizontal, 8).padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color.secondary.opacity(selected ? 0.16 : hovering ? 0.09 : 0), in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
        .onHover { hovering = $0 }
    }
}

/// What a review opens on: its title and description, Claude's overview, the commits of a range,
/// and the tiers, groups and files with their viewed progress. Each row jumps into the review.
struct ReviewFrontPage: View {
    @Bindable var ws: Workspace
    @Bindable var review: ReviewSession
    @State private var descriptionOpen = false

    private static let shownFiles = 12

    var body: some View {
        VStack(spacing: 0) {
            PageBar {
                Image(systemName: ReviewTargetMenu.icon(review)).foregroundStyle(.secondary)
                Text("Review").foregroundStyle(.secondary)
                Text(verbatim: ReviewTargetMenu.name(review)).fontWeight(.medium)
                Spacer()
                if review.follows {
                    HStack(spacing: 4) { Circle().fill(Tint.positive).frame(width: 6, height: 6); Text("following @") }
                        .foregroundStyle(.secondary).help("Reloads as files change on disk and as @ moves")
                } else if let h = review.loadedHead {
                    Text(verbatim: "fixed at " + h.prefix(8)).foregroundStyle(.secondary)
                }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    head
                    if review.state == .ready, !review.files.isEmpty {
                        if !review.body.isEmpty { descriptionSection }
                        overviewSection
                        if review.rangeCommits.count > 1 { commitsSection }
                        tiersSection
                        groupsSection
                        filesSection
                    }
                }
                .padding(.horizontal, 32).padding(.vertical, 24)
                .frame(maxWidth: 780, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color(nsColor: Theme.background))
    }

    // MARK: Head

    private var head: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(review.title.isEmpty ? ReviewTargetMenu.name(review) : review.title)
                .font(.title2.weight(.semibold)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let pr = review.pullRequest {
                HStack(spacing: 6) {
                    Tag(pr.isDraft ? "Draft" : pr.state.capitalized, tint: pr.isDraft ? .secondary : pr.state == "OPEN" ? Tint.positive : Tint.merged)
                    Text(verbatim: "\(pr.author) → \(pr.baseRef)").foregroundStyle(.secondary)
                    ChecksSummary(checks: pr.checks)
                    let open = pr.threads.filter { !$0.isResolved }.count
                    if open > 0 { Text(verbatim: "\(open) unresolved").foregroundStyle(Tint.caution) }
                }
                .font(.callout)
            }
            switch review.state {
            case .loading(let s):
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text(s) }.font(.callout).foregroundStyle(.secondary)
            case .failed(let e):
                Text(e).font(.callout).foregroundStyle(Tint.negative).textSelection(.enabled)
            default:
                if review.files.isEmpty {
                    Text(review.tracksWorkingCopy ? "The working copy has no changes." : "This review has no changes.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text(verbatim: stats).font(.callout).foregroundStyle(.secondary)
                    actions.padding(.top, 8)
                }
            }
        }
    }

    private var stats: String {
        let p = review.progress
        let low = review.allHunks.count - p.total
        var parts: [String] = []
        if let c = review.selectedCommitInfo { parts.append("commit \(c.short)") }
        else if review.rangeCommits.count > 1 { parts.append("\(review.rangeCommits.count) commits") }
        parts.append(review.files.count == 1 ? "1 file" : "\(review.files.count) files")
        parts.append("+\(review.addedCount) −\(review.removedCount)")
        parts.append(p.total > 0 ? "\(p.viewed) of \(p.total) important hunks reviewed" : "nothing important")
        if low > 0 { parts.append("\(low) low-signal") }
        return parts.joined(separator: " · ")
    }

    private var actions: some View {
        let p = review.progress
        return HStack(spacing: 10) {
            Button(p.viewed == 0 || p.viewed >= p.total ? "Start at the First Hunk" : "Continue at the Next Unviewed Hunk") { ws.startReading() }
                .buttonStyle(.borderedProminent)
                .help("Return continues where the review stands; J always goes to the first hunk in the list")
            Button { Task { await review.triageWithClaude() } } label: {
                Label(review.llm.values.contains { $0.pass == .deep } ? "Re-run Deep Triage" : "Deep Triage", systemImage: "sparkles")
            }
            .disabled(review.triaging)
            if review.triaging {
                HStack(spacing: 4) { ProgressView().controlSize(.mini); Text(review.triageState ?? "Triaging").lineLimit(1) }
                    .font(.caption).foregroundStyle(Tint.claude)
            } else {
                HStack(spacing: 4) { KeyCap("↩"); Text("continue"); KeyCap("J"); Text("first hunk") }
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Sections

    private func section<Trailing: View, Content: View>(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() },
                                                         @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.headline)
                trailing()
            }
            content()
        }
    }

    private var descriptionSection: some View {
        let text = Prose.unwrap(review.body)
        let long = text.count > 1200 || text.split(separator: "\n", omittingEmptySubsequences: false).count > 14
        return section("Description") {
            Text(Self.inlineMarkdown(text)).font(.body).lineSpacing(3).lineLimit(long && !descriptionOpen ? 12 : nil)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 640, alignment: .leading)
            if long { Button(descriptionOpen ? "Less" : "More") { descriptionOpen.toggle() }.buttonStyle(.link) }
        }
    }

    /// Prose with its inline markdown (code spans, emphasis, links) styled and its line breaks kept.
    static func inlineMarkdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }

    private var overviewSection: some View {
        section("Overview") {
            if review.overview != nil {
                Label("deep triage", systemImage: "sparkles").font(.caption).foregroundStyle(Tint.claude)
                if review.overviewIsStale { Tag("before latest edits", tint: Tint.caution) }
            }
        } content: {
            if let o = review.overview {
                Text(Self.inlineMarkdown(o)).font(.body).lineSpacing(3).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 640, alignment: .leading)
            } else {
                Text("Deep triage has not run on this change. It reads the code at the change's head, then writes an overview here, a summary for each hunk and a reading order.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 640, alignment: .leading)
            }
        }
    }

    private var commitsSection: some View {
        let commits = review.rangeCommits
        return section("Commits") {
            Text("Pick one to review it on its own").font(.caption).foregroundStyle(.secondary)
        } content: {
            VStack(spacing: 0) {
                PageRow(selected: review.selectedCommit == nil) { review.selectCommit(nil) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "square.stack").foregroundStyle(.secondary).frame(width: 14)
                        Text(verbatim: "All \(commits.count) commits")
                        Spacer()
                    }
                }
                ForEach(Array(commits.enumerated()), id: \.element.id) { i, c in
                    PageRow(selected: review.selectedCommit == c.id) { review.selectCommit(c.id) } label: {
                        HStack(spacing: 10) {
                            Text(verbatim: String(i + 1)).font(.codeCaption).foregroundStyle(.tertiary).frame(width: 14)
                            Text(verbatim: c.short).font(.code).foregroundStyle(Tint.changeID).frame(width: 66, alignment: .leading)
                            Text(c.title.isEmpty ? "(no description)" : c.title).lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 8)
                            Text(c.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
            .padding(.horizontal, -8)
        }
    }

    private var tiersSection: some View {
        section("Tiers") {
            VStack(spacing: 0) {
                ForEach(review.tierCounts) { c in
                    PageRow {
                        let hs = review.hunks(in: c.tier)
                        if c.tier.isLowSignal { ws.showCards(.lowSignal, at: review.entry(in: hs)) } else { open(hs) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: c.tier.glyph).font(.glyph).foregroundStyle(c.tier.color).frame(width: 14)
                            Text(c.tier.title).foregroundStyle(c.tier.color).frame(width: 130, alignment: .leading)
                            Text(verbatim: c.total == 1 ? "1 hunk" : "\(c.total) hunks").foregroundStyle(.secondary).frame(width: 70, alignment: .leading)
                            ProgressView(value: Double(c.viewed), total: Double(max(1, c.total))).tint(c.tier.color).frame(maxWidth: 220)
                            Spacer(minLength: 8)
                            viewedCount(c.viewed, c.total)
                        }
                    }
                }
            }
            .padding(.horizontal, -8)
        }
    }

    private var groups: [(group: HunkGroup, tier: ChangeTier, hunks: [Hunk])] {
        review.tierSections.flatMap { s in
            s.items.compactMap { item -> (HunkGroup, ChangeTier, [Hunk])? in
                if case .group(let g, let hs) = item { return (g, s.tier, hs) }
                return nil
            }
        }
    }

    @ViewBuilder private var groupsSection: some View {
        let groups = groups
        if !groups.isEmpty {
            section("Groups") {
                Text("Related hunks, read together").font(.caption).foregroundStyle(.secondary)
            } content: {
                VStack(spacing: 0) {
                    ForEach(groups, id: \.group.id) { g in
                        PageRow { ws.showCards(.group(g.group.id)) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: g.tier.glyph).font(.glyph).foregroundStyle(g.tier.color).frame(width: 14)
                                Text(g.group.title).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.tail)
                                Text(verbatim: "\(g.hunks.count) hunks · \(Set(g.hunks.map(\.path)).count) files" + (g.group.rationale.map { " · " + $0 } ?? ""))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                                Spacer(minLength: 8)
                                viewedCount(g.hunks.filter(review.isViewed).count, g.hunks.count)
                            }
                        }
                        .help(g.group.rationale ?? g.group.title)
                    }
                }
                .padding(.horizontal, -8)
            }
        }
    }

    private var filesSection: some View {
        let maps = review.fileMaps
        let most = max(1, maps.map(\.total).max() ?? 1)
        return section("Files") {
            Text("by the tiers of their hunks").font(.caption).foregroundStyle(.secondary)
        } content: {
            VStack(spacing: 0) {
                ForEach(maps.prefix(Self.shownFiles)) { m in
                    PageRow { open(review.files.first { $0.path == m.path }?.hunks ?? []) } label: {
                        HStack(spacing: 10) {
                            Text(m.path.lastPathComponent).font(.code).lineLimit(1).truncationMode(.middle).frame(width: 190, alignment: .leading)
                            HStack(spacing: 2) {
                                ForEach(m.tiers) { t in
                                    RoundedRectangle(cornerRadius: 2).fill(t.tier.isLowSignal ? Color.secondary.opacity(0.35) : t.tier.color)
                                        .frame(width: max(4, 240 * CGFloat(t.total) / CGFloat(most)), height: 8)
                                        .help("\(t.tier.title): \(t.total)")
                                }
                            }
                            Spacer(minLength: 8)
                            viewedCount(m.viewed, m.total)
                        }
                    }
                    .help(m.path)
                }
            }
            .padding(.horizontal, -8)
            if maps.count > Self.shownFiles {
                Text(verbatim: "\(maps.count - Self.shownFiles) more files, in the review list's Files mode").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func viewedCount(_ viewed: Int, _ total: Int) -> some View {
        HStack(spacing: 4) {
            if viewed == total { Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(Tint.positive) }
            Text(verbatim: "\(viewed)/\(total)").font(.codeCaption).foregroundStyle(.secondary)
        }
        .fixedSize()
        .help("\(viewed) of \(total) viewed")
    }

    /// Opens the first hunk of `hunks` that is not viewed yet.
    private func open(_ hunks: [Hunk]) {
        if let h = review.entry(in: hunks) { ws.selectHunk(h) }
    }
}

/// The review list's first entry, which shows the review's front page.
struct ReviewOverviewRow: View {
    @Bindable var ws: Workspace
    let review: ReviewSession

    var body: some View {
        PageRow(selected: ws.reviewPage == .overview) { ws.showReviewOverview() } label: {
            HStack(spacing: 6) {
                Image(systemName: "doc.text.image").foregroundStyle(.secondary)
                Text("Review overview").font(.callout.weight(.medium))
                Spacer()
                if review.rangeCommits.count > 1 {
                    Text(verbatim: review.selectedCommitInfo?.short ?? "\(review.rangeCommits.count) commits").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 6).padding(.top, 6)
        .help("The review's front page: description, overview, commits, tiers and groups")
    }
}
