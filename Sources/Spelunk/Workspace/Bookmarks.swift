import Foundation

/// A jj bookmark, local or on a remote.
struct BookmarkRef: Identifiable, Hashable {
    var name: String
    /// Nil for a local bookmark.
    var remote: String?
    var changeId: String
    var commitId: String
    var time: Int
    var ago: String
    var description: String

    var id: String { label }
    var label: String { remote.map { "\(name)@\($0)" } ?? name }
    /// A revset naming exactly this bookmark, whatever characters its name has.
    var revset: String {
        let q = { (s: String) in "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        return remote.map { q(name) + "@" + q($0) } ?? q(name)
    }

    /// Remotes in the order a bookmark's copies are compared against: the project's own repository
    /// before a fork.
    static func remoteRank(_ remote: String?) -> Int {
        switch remote {
        case nil: 0
        case "upstream": 1
        case "origin": 2
        default: 3
        }
    }
}

/// Where `@` stands: the bookmark it was started from, how many changes of its own sit on top, and
/// how many commits the newest copy of that bookmark has that `@` does not.
struct Position: Equatable {
    var base: String
    var ahead: Int
    /// The bookmark `behind` counts against: the base itself, or for a local bookmark, its copy on
    /// a remote.
    var latest: BookmarkRef?
    var behind: Int
}

extension SCMService {
    private static let field = "␟"

    private func query(_ args: [String]) async -> String? {
        try? await Shell.output("jj", args + ["--ignore-working-copy", "--color", "never"], cwd: root)
    }

    /// How many commits `revset` has, up to `limit`; nil when it does not resolve.
    private func count(_ revset: String, limit: Int = 1000) async -> Int? {
        await query(["log", "--no-graph", "--limit", String(limit), "-r", revset, "-T", "\".\""]).map(\.count)
    }

    private func resolve(_ revset: String) async -> String? {
        await query(["log", "--no-graph", "--limit", "1", "-r", revset, "-T", "commit_id.short(12)"])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func loadBookmarks() async {
        let f = Self.field
        let template = "if(normal_target && remote != \"git\", " + [
            "name", "remote", "normal_target.change_id().short(8)", "normal_target.commit_id().short(12)",
            "normal_target.committer().timestamp().format(\"%s\")", "normal_target.committer().timestamp().ago()",
            "normal_target.description().first_line()",
        ].joined(separator: " ++ \"\(f)\" ++ ") + " ++ \"\\n\")"
        guard let out = await query(["bookmark", "list", "--all-remotes", "-T", template]) else { return }
        bookmarkRefs = out.split(separator: "\n").compactMap { line in
            let p = line.components(separatedBy: f)
            guard p.count == 7 else { return nil }
            return BookmarkRef(name: p[0], remote: p[1].isEmpty ? nil : p[1], changeId: p[2], commitId: p[3],
                               time: Int(p[4]) ?? 0, ago: p[5], description: p[6])
        }
        .sorted { $0.time != $1.time ? $0.time > $1.time : BookmarkRef.remoteRank($0.remote) < BookmarkRef.remoteRank($1.remote) }
    }

    /// Finds the bookmark `@` was started from: the one last switched to while its commit is still
    /// under `@`, otherwise the nearest bookmarked ancestor of `@`.
    func refreshPosition(kind: VCSKind) async {
        self.kind = kind
        guard kind == .jj else { position = nil; return }
        await loadBookmarks()
        var base: (ref: BookmarkRef, commit: String)?
        if let f = followed, let ref = bookmarkRefs.first(where: { $0.name == f.name && $0.remote == f.remote }),
           await count("\(f.commit) & ::@") == 1 {
            base = (ref, f.commit)
        } else if let f = followed, await resolve(f.commit) == nil || bookmarkRefs.allSatisfy({ $0.name != f.name || $0.remote != f.remote }) {
            followed = nil
        }
        if base == nil {
            let f = Self.field
            let names = "local_bookmarks.map(|b| b.name()).join(\" \") ++ \"\(f)\" ++ " +
                "remote_bookmarks.filter(|b| b.remote() != \"git\").map(|b| b.name() ++ \"@\" ++ b.remote()).join(\" \")"
            if let out = await query(["log", "--no-graph", "--limit", "1", "-r", "heads(::@ & (bookmarks() | remote_bookmarks()))",
                                      "-T", "commit_id.short(12) ++ \"\(f)\" ++ " + names]) {
                let p = out.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: f)
                let labels = p.dropFirst().flatMap { $0.split(separator: " ").map(String.init) }
                let refs = labels.compactMap { l in bookmarkRefs.first { $0.label == l } }
                if p.count == 3, let best = refs.min(by: { BookmarkRef.remoteRank($0.remote) < BookmarkRef.remoteRank($1.remote) }) {
                    base = (best, p[0])
                }
            }
        }
        guard let base else { position = nil; return }
        let latest = base.ref.remote != nil ? base.ref
            : bookmarkRefs.filter { $0.name == base.ref.name && $0.remote != nil }
                .min { BookmarkRef.remoteRank($0.remote) < BookmarkRef.remoteRank($1.remote) } ?? base.ref
        position = Position(base: base.ref.label,
                            ahead: await count("(\(base.commit)..@) ~ (@ & empty())") ?? 0,
                            latest: latest,
                            behind: await count("@..\(latest.revset)") ?? 0)
    }

    /// Starts a new change on the bookmark, fetching it from its remote first when it has one.
    func switchTo(_ b: BookmarkRef) async {
        var fetchFailure: String?
        if let remote = b.remote {
            busy = "Fetching \(b.label)"
            let r = try? await Shell.run("jj", ["git", "fetch", "--remote", "exact:" + remote, "--branch", "exact:" + b.name, "--color", "never"], cwd: root)
            if r?.ok != true { fetchFailure = r?.stderr.trimmingCharacters(in: .whitespacesAndNewlines) ?? "jj not available" }
        }
        let switched = await run(["new", b.revset], label: "Switching to \(b.label)")
        if switched, let commit = await resolve(b.revset) { followed = (b.name, b.remote, commit) }
        if let fetchFailure, switched { lastError = "Could not fetch \(b.label), so this is the copy fetched last: \(fetchFailure)" }
        await refreshPosition(kind: kind)
    }

    /// Moves `@` and the changes under it that are not on the bookmark onto the bookmark's newest commit.
    func rebaseOnto(_ b: BookmarkRef) async {
        if await run(["rebase", "-b", "@", "-d", b.revset], label: "Rebasing onto \(b.label)"), let commit = await resolve(b.revset) {
            followed = (b.name, b.remote, commit)
        }
        await refreshPosition(kind: kind)
    }

    func fetchAllRemotes() async {
        await run(["git", "fetch", "--all-remotes"], label: "Fetching all remotes")
        await refreshPosition(kind: kind)
    }
}
