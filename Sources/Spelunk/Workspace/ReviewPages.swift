import Foundation

/// A page of the active review shown in the editor area in place of a file.
enum ReviewPage: Equatable {
    /// The review's front page: description, overview, commits, tiers, groups and files.
    case overview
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
}
