import Foundation

/// A page of the active review shown in the editor area in place of a file.
enum ReviewPage: Equatable {
    /// The review's front page: description, overview, commits, tiers, groups and files.
    case overview
    /// The hunks of one group of the review list, by the group's id, as excerpt cards.
    case group(String)
    /// The hunks of the Low signal box as excerpt cards.
    case lowSignal

    /// Whether the page stacks hunks as cards.
    var hasCards: Bool { self != .overview }
}

/// One line of a hunk as an excerpt card shows it.
struct ExcerptLine: Equatable {
    var kind: DiffLineKind
    /// The zero-based line in the version the line belongs to: the old file for a removed line,
    /// the new file otherwise.
    var line: Int
    var text: String
}

/// The part of a hunk an excerpt card shows.
struct HunkExcerpt: Equatable {
    var lines: [ExcerptLine]
    /// Lines of the hunk past the end of the excerpt.
    var hidden: Int

    /// A hunk longer than this shows its first lines and a count of the rest.
    static let limit = 36

    init(_ hunk: Hunk, limit: Int = HunkExcerpt.limit) {
        let shown = hunk.lines.count > limit ? hunk.lines.prefix(limit) : hunk.lines[...]
        lines = shown.map { ExcerptLine(kind: $0.kind, line: ($0.kind == .removed ? $0.oldLine : $0.newLine) ?? 0, text: $0.text) }
        hidden = hunk.lines.count - shown.count
    }
}

/// How many hunks a tier has and how many of them are viewed.
struct TierCount: Identifiable, Equatable {
    var tier: ChangeTier
    var total: Int
    var viewed: Int
    var id: ChangeTier { tier }
}

/// One file of a review as its hunks' tiers.
struct FileTierMap: Identifiable, Equatable {
    var path: String
    /// The file's tiers in order of importance, each with its hunk and viewed counts.
    var tiers: [TierCount]
    var id: String { path }
    var total: Int { tiers.reduce(0) { $0 + $1.total } }
    var viewed: Int { tiers.reduce(0) { $0 + $1.viewed } }
}

enum ReviewDigest {
    /// The card `d` steps from the selected one. With nothing on the page selected it is the first
    /// card going forward and the last going back; past either end there is none.
    static func step(_ cards: [Hunk], from selected: String?, by d: Int) -> Hunk? {
        guard !cards.isEmpty else { return nil }
        guard let i = cards.firstIndex(where: { $0.id == selected }) else { return d > 0 ? cards[0] : cards[cards.count - 1] }
        return cards.indices.contains(i + d) ? cards[i + d] : nil
    }

    /// The tiers that have hunks, most important first.
    static func tierCounts(_ hunks: [Hunk], tier: (Hunk) -> ChangeTier, viewed: (Hunk) -> Bool) -> [TierCount] {
        var counts: [ChangeTier: TierCount] = [:]
        for h in hunks {
            let t = tier(h)
            counts[t, default: TierCount(tier: t, total: 0, viewed: 0)].total += 1
            if viewed(h) { counts[t]?.viewed += 1 }
        }
        return ChangeTier.allCases.compactMap { counts[$0] }
    }

    /// Files ordered by their most important hunk, then by how many hunks they have of it.
    static func fileMaps(_ files: [FileDiff], tier: (Hunk) -> ChangeTier, viewed: (Hunk) -> Bool) -> [FileTierMap] {
        files.filter { !$0.hunks.isEmpty }
            .map { FileTierMap(path: $0.path, tiers: tierCounts($0.hunks, tier: tier, viewed: viewed)) }
            .sorted { a, b in
                guard let x = a.tiers.first, let y = b.tiers.first else { return false }
                return x.tier != y.tier ? x.tier < y.tier : x.total != y.total ? x.total > y.total : a.path < b.path
            }
    }
}

extension ReviewSession {
    var tierCounts: [TierCount] { ReviewDigest.tierCounts(allHunks, tier: tier(of:), viewed: isViewed) }
    var fileMaps: [FileTierMap] { ReviewDigest.fileMaps(files, tier: tier(of:), viewed: isViewed) }

    /// Where to start reading a set of hunks: the first not yet viewed, or the first.
    func entry(in hunks: [Hunk]) -> Hunk? { hunks.first { !isViewed($0) } ?? hunks.first }

    var lowSignalHunks: [Hunk] { ChangeTier.lowSignal.flatMap { hunks(in: $0) } }

    /// A group of the importance list and its members, by the group's id.
    func listedGroup(id: String) -> (group: HunkGroup, hunks: [Hunk])? {
        for s in tierSections {
            for case .group(let g, let hs) in s.items where g.id == id { return (g, hs) }
        }
        return nil
    }

    /// The hunks a page stacks as cards, in the review list's order.
    func hunks(on page: ReviewPage) -> [Hunk] {
        switch page {
        case .overview: []
        case .group(let id): listedGroup(id: id)?.hunks ?? []
        case .lowSignal: lowSignalHunks
        }
    }

    /// The page that has a card for the hunk: its group's, or the Low signal box's.
    func page(holding h: Hunk) -> ReviewPage? {
        if tier(of: h).isLowSignal { return .lowSignal }
        return listedGroup(of: h).map { .group($0.id) }
    }
}

extension Workspace {
    /// Shows the active review's front page in the editor area.
    func showReviewOverview() {
        guard review != nil else { return }
        reviewPage = .overview
    }

    /// Leaves the front page for the review's first hunk, or the next unviewed important one once
    /// some are viewed.
    func startReading() {
        guard let r = review else { return }
        if r.progress.viewed > 0, r.progress.viewed < r.progress.total { ReviewNav.nextImportant(self) } else { ReviewNav.next(self) }
    }

    /// The cards of the page being shown; empty on the front page or with no page.
    var pageHunks: [Hunk] {
        guard let p = reviewPage, let r = review else { return [] }
        return r.hunks(on: p)
    }

    /// Shows a group's or the Low signal box's hunks as one page of cards, with `hunk` selected, or
    /// the selection kept when it is on the page, or else the first card not viewed yet.
    func showCards(_ page: ReviewPage, at hunk: Hunk? = nil) {
        guard let r = review else { return }
        let cards = r.hunks(on: page)
        guard !cards.isEmpty else { statusMessage = "That group is no longer in the review"; return }
        reviewPage = page
        if let target = hunk ?? cards.first(where: { $0.id == selectedHunkID }) ?? r.entry(in: cards), target.id != selectedHunkID {
            selectHunk(target)
        }
    }

    /// Switches between the selected hunk in its file and the page of cards it belongs to.
    func toggleCards() {
        guard let r = review else { return }
        let selected = r.allHunks.first { $0.id == selectedHunkID }
        if reviewPage?.hasCards == true {
            if let selected { openInFile(selected) } else { reviewPage = nil }
        } else if let selected, let page = r.page(holding: selected) {
            showCards(page, at: selected)
        } else {
            statusMessage = selected == nil ? "Select a hunk to see its group as a page" : "This hunk is not in a group"
        }
    }

    /// Shows `page`, or when it is already shown, leaves it for the selected hunk in its file.
    func toggleCards(_ page: ReviewPage) {
        guard reviewPage == page else { showCards(page); return }
        if let selected = review?.allHunks.first(where: { $0.id == selectedHunkID }) { openInFile(selected) } else { reviewPage = nil }
    }

    /// Leaves the page of cards and shows the hunk in its file.
    func openInFile(_ h: Hunk) {
        reviewPage = nil
        selectHunk(h)
    }

    /// Toggles viewed on the selected card and moves to the page's next card not viewed yet.
    func markViewedOnPage() {
        guard let r = review, let id = selectedHunkID else { return }
        let cards = pageHunks
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return }
        r.toggleViewed(cards[i])
        guard r.isViewed(cards[i]) else { return }
        if let next = (cards[(i + 1)...] + cards[..<i]).first(where: { !r.isViewed($0) }) { selectHunk(next) }
    }
}
