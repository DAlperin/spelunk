import Foundation

/// One checkout of a repository: the main working tree, a linked git worktree, or a jj workspace.
struct Checkout: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable { case main, linked, jjWorkspace }

    var path: String
    var kind: Kind
    /// The git branch checked out, without `refs/heads/`.
    var branch: String?
    /// The jj workspace name.
    var workspace: String?
    /// The commit the checkout is on: git's HEAD, or a jj workspace's working-copy commit.
    var head: String?
    var locked = false
    /// The directory is gone; git keeps the entry until `git worktree prune`.
    var missing = false

    var subject: String?
    /// Commits on `head` that the window's own checkout does not have.
    var ahead: Int?
    /// Where `head` and the window's checkout part: the base of a review of `head`'s commits.
    var forkPoint: String?
    /// Files changed and not committed (git), or changed in the working-copy commit (jj).
    var uncommitted: Int?
    /// The checkout is a jj workspace, so `uncommitted` counts the files in its `@`.
    var countsWorkingCopyCommit = false
    /// The latest change seen on disk: the checkout's index, HEAD or a changed file.
    var lastActivity: Date?

    var id: String { path }

    /// The branch, else the jj workspace's name, else the folder's.
    var name: String {
        if let branch { return branch }
        if let workspace, workspace != "default" { return workspace }
        return (path as NSString).lastPathComponent
    }

    func isActive(now: Date = Date()) -> Bool {
        guard let lastActivity else { return false }
        return now.timeIntervalSince(lastActivity) < Worktrees.activeWindow
    }
}

enum Worktrees {
    /// A checkout changed within this many seconds counts as being worked on.
    static let activeWindow: TimeInterval = 120

    /// Parses `git worktree list --porcelain`. The first entry is the main working tree; bare
    /// repositories have no files to show and are left out.
    static func parseGit(_ text: String) -> [Checkout] {
        var out: [Checkout] = []
        var current: Checkout?
        var bare = false
        func flush() {
            if let c = current, !bare { out.append(c) }
            current = nil
            bare = false
        }
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.isEmpty { flush(); continue }
            let (key, value) = line.firstIndex(of: " ").map { (String(line[..<$0]), String(line[line.index(after: $0)...])) } ?? (line, "")
            switch key {
            case "worktree":
                flush()
                current = Checkout(path: value, kind: out.isEmpty ? .main : .linked)
            case "HEAD": current?.head = value
            case "branch": current?.branch = value.hasPrefix("refs/heads/") ? String(value.dropFirst("refs/heads/".count)) : value
            case "bare": bare = true
            case "locked": current?.locked = true
            case "prunable": current?.missing = true
            default: break
            }
        }
        flush()
        return out
    }

    /// The template for `jj workspace list -T`: name, working-copy commit, root, separated by tabs.
    static let jjTemplate = #"name ++ "\t" ++ target.commit_id() ++ "\t" ++ root ++ "\n""#

    /// Parses `jj workspace list` output made with `jjTemplate`. A workspace whose root jj does not
    /// record has an empty path and is left out.
    static func parseJJ(_ text: String) -> [Checkout] {
        text.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 3, !f[2].isEmpty else { return nil }
            return Checkout(path: f[2], kind: .jjWorkspace, workspace: f[0], head: f[1].isEmpty ? nil : f[1])
        }
    }

    /// git worktrees and jj workspaces as one list. A path in both keeps git's kind and branch and
    /// takes jj's workspace name and working-copy commit, which is newer than git's HEAD in a
    /// colocated repository. Checkouts under `hidden` (Spelunk's own review checkouts) are left out.
    static func merge(git: [Checkout], jj: [Checkout], hidden: [String]) -> [Checkout] {
        var out = git
        for w in jj {
            if let i = out.firstIndex(where: { samePath($0.path, w.path) }) {
                out[i].workspace = w.workspace
                if w.head != nil { out[i].head = w.head }
            } else {
                out.append(w)
            }
        }
        if !out.contains(where: { $0.kind == .main }), let i = out.firstIndex(where: { $0.workspace == "default" }) { out[i].kind = .main }
        return out.filter { c in !hidden.contains { h in c.path == h || c.path.hasPrefix(h.hasSuffix("/") ? h : h + "/") } }
    }

    /// The main checkout first, then the others by latest activity, then by name.
    static func ordered(_ list: [Checkout]) -> [Checkout] {
        list.sorted { a, b in
            if (a.kind == .main) != (b.kind == .main) { return a.kind == .main }
            let da = a.lastActivity ?? .distantPast, db = b.lastActivity ?? .distantPast
            if da != db { return da > db }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    static func samePath(_ a: String, _ b: String) -> Bool {
        URL(fileURLWithPath: a).standardizedFileURL.path == URL(fileURLWithPath: b).standardizedFileURL.path
    }

    /// "active now", "4 min ago", "3 h ago", "2 d ago".
    static func activityLabel(_ date: Date?, now: Date = Date()) -> String? {
        guard let date else { return nil }
        let s = now.timeIntervalSince(date)
        if s < activeWindow { return "active now" }
        if s < 3600 { return "\(Int(s / 60)) min ago" }
        if s < 86400 { return "\(Int(s / 3600)) h ago" }
        return "\(Int(s / 86400)) d ago"
    }

    /// Paths of changed files in `git status --porcelain=v1` output, relative to the checkout.
    static func statusPaths(_ text: String) -> [String] {
        text.split(separator: "\n").compactMap { line in
            guard line.count > 3 else { return nil }
            let p = String(line.dropFirst(3))
            if let arrow = p.range(of: " -> ") { return String(p[arrow.upperBound...]) }
            return p
        }
    }

    /// Where Spelunk keeps its own checkouts of review heads, which are git worktrees too.
    static var hiddenRoots: [String] {
        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Spelunk")
        return Array(Set([AppPaths.base.standardizedFileURL.path, fallback.standardizedFileURL.path]))
    }
}

/// The checkouts of a window's repository, and what each one holds.
@MainActor @Observable
final class WorktreeService {
    let root: URL
    private(set) var checkouts: [Checkout] = []
    private(set) var loaded = false
    private(set) var refreshing = false
    @ObservationIgnored private var pending = false

    init(root: URL) { self.root = root }

    /// The window's own checkout.
    var current: Checkout? { checkouts.first { Worktrees.samePath($0.path, root.path) } }
    var others: [Checkout] { checkouts.filter { !Worktrees.samePath($0.path, root.path) } }
    /// The repository's name: the main checkout's folder.
    var repositoryName: String {
        (checkouts.first { $0.kind == .main }?.path as NSString?)?.lastPathComponent ?? root.lastPathComponent
    }
    /// The window shows a checkout other than the main one.
    var isLinked: Bool { current.map { $0.kind != .main } ?? false }

    func refresh(vcs: VCSKind) async {
        guard vcs != .none else { checkouts = []; loaded = true; return }
        if refreshing { pending = true; return }
        refreshing = true
        defer { refreshing = false }
        repeat {
            pending = false
            checkouts = Worktrees.ordered(await Self.load(root: root, vcs: vcs))
            loaded = true
        } while pending
    }

    nonisolated static func load(root: URL, vcs: VCSKind) async -> [Checkout] {
        async let gitText = Shell.run("git", ["worktree", "list", "--porcelain"], cwd: root, timeout: 10)
        async let jjText = vcs == .jj ? Shell.run("jj", ["workspace", "list", "--ignore-working-copy", "--no-pager", "-T", Worktrees.jjTemplate], cwd: root, timeout: 10) : nil
        let git = (try? await gitText).flatMap { $0.ok ? Worktrees.parseGit($0.stdout) : nil } ?? []
        let jj = (try? await jjText).flatMap { $0?.ok == true ? Worktrees.parseJJ($0!.stdout) : nil } ?? []
        let list = Worktrees.merge(git: git, jj: jj, hidden: Worktrees.hiddenRoots)
        guard list.count > 1 else { return list }
        let here = list.first { Worktrees.samePath($0.path, root.path) }
        let hasGit = vcs == .git ? true : (try? await Shell.run("git", ["rev-parse", "--git-dir"], cwd: root, timeout: 5))?.ok == true
        return await withTaskGroup(of: (Int, Checkout).self) { group in
            for (i, c) in list.enumerated() {
                group.addTask { (i, await details(c, here: here, root: root, useGit: hasGit)) }
            }
            var out = list
            for await (i, c) in group { out[i] = c }
            return out
        }
    }

    /// Fills in the subject, the commits ahead of `here`, the uncommitted files and the last activity.
    nonisolated static func details(_ c: Checkout, here: Checkout?, root: URL, useGit: Bool) async -> Checkout {
        var c = c
        guard !c.missing, FileManager.default.fileExists(atPath: c.path) else { c.missing = true; return c }
        let dir = URL(fileURLWithPath: c.path)
        if let head = c.head {
            if useGit {
                c.subject = try? await Shell.output("git", ["log", "-1", "--format=%s", head], cwd: root).trimmingCharacters(in: .whitespacesAndNewlines)
                if let base = here?.head, !Worktrees.samePath(c.path, here?.path ?? "") {
                    c.forkPoint = try? await Shell.output("git", ["merge-base", base, head], cwd: root).trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                    if let n = try? await Shell.output("git", ["rev-list", "--count", "\(base)..\(head)"], cwd: root) { c.ahead = Int(n.trimmingCharacters(in: .whitespacesAndNewlines)) }
                }
            } else {
                c.subject = try? await Shell.output("jj", ["log", "--no-graph", "--ignore-working-copy", "-r", head, "-T", "description.first_line()"], cwd: root).trimmingCharacters(in: .whitespacesAndNewlines)
                if let base = here?.head, !Worktrees.samePath(c.path, here?.path ?? "") {
                    c.forkPoint = try? await Shell.output("jj", ["log", "--no-graph", "--ignore-working-copy", "-r", "heads(::\(base) & ::\(head))", "-T", "commit_id"], cwd: root).trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                    if let ids = try? await Shell.output("jj", ["log", "--no-graph", "--ignore-working-copy", "-r", "::\(head) ~ ::\(base)", "-T", "commit_id ++ \"\\n\""], cwd: root) {
                        c.ahead = ids.split(separator: "\n").count
                    }
                }
            }
        }
        var changed: [String] = []
        let isJJ = FileManager.default.fileExists(atPath: dir.appendingPathComponent(".jj").path)
        if isJJ {
            c.countsWorkingCopyCommit = true
            if let s = try? await Shell.output("jj", ["diff", "--summary", "--ignore-working-copy", "-r", "@"], cwd: dir, timeout: 15) {
                changed = s.split(separator: "\n").compactMap { l in l.count > 2 ? String(l.dropFirst(2)) : nil }
            }
        } else if let s = try? await Shell.output("git", ["--no-optional-locks", "status", "--porcelain=v1", "--untracked-files=normal"], cwd: dir, timeout: 15) {
            changed = Worktrees.statusPaths(s)
        }
        c.uncommitted = changed.count
        c.lastActivity = lastActivity(dir, changed: changed, isJJ: isJJ)
        return c
    }

    /// The newest modification time among the checkout's VCS bookkeeping and its changed files.
    nonisolated static func lastActivity(_ dir: URL, changed: [String], isJJ: Bool) -> Date? {
        let fm = FileManager.default
        var paths: [URL] = changed.prefix(200).map { dir.appendingPathComponent($0) }
        let dotGit = dir.appendingPathComponent(".git")
        var gitDir = dotGit
        if let text = try? String(contentsOf: dotGit, encoding: .utf8), text.hasPrefix("gitdir:") {
            let p = text.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines)
            gitDir = URL(fileURLWithPath: p, relativeTo: dir).standardizedFileURL
        }
        paths += ["index", "HEAD", "logs/HEAD"].map { gitDir.appendingPathComponent($0) }
        if isJJ { paths += ["working_copy", "working_copy/tree_state", "working_copy/checkout"].map { dir.appendingPathComponent(".jj").appendingPathComponent($0) } }
        return paths.compactMap { (try? fm.attributesOfItem(atPath: $0.path))?[.modificationDate] as? Date }.max()
    }

    /// A review of the commits `c` has and the window's checkout does not, from where they part.
    /// jj names them by commit when it knows the head, which gives the review its description and
    /// commit list; otherwise git compares the two commits.
    func reviewTarget(for c: Checkout, vcs: VCSKind) async -> ReviewTarget? {
        guard let fullHead = c.head, let fullBase = c.forkPoint, (c.ahead ?? 0) > 0 else { return nil }
        let head = String(fullHead.prefix(12)), base = String(fullBase.prefix(12))
        if vcs == .jj, (try? await Shell.run("jj", ["log", "--no-graph", "--ignore-working-copy", "-r", head, "-T", "commit_id"], cwd: root, timeout: 10))?.ok == true {
            return .jj(from: base, to: head)
        }
        return .git(base: base, head: head)
    }
}
