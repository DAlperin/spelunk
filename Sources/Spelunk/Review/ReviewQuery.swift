import Foundation

/// What the text typed into the review picker asks for, read from its shape alone.
enum ReviewQuery: Equatable, Sendable {
    case empty
    /// `#123`, `pr 123`, a pull request URL, or a short bare number.
    case pullRequest(Int)
    /// `a..b` or `a...b`; a side left out is the empty string.
    case range(from: String, to: String)
    /// A change id, commit id, bookmark, git ref or any other revset.
    case revision(String)

    /// Bare numbers up to this many digits are pull request numbers; longer ones are commit ids.
    static let longestBareNumber = 6

    static func parse(_ text: String) -> ReviewQuery {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return .empty }
        if let n = pullRequestNumber(q) { return .pullRequest(n) }
        if let (from, to) = splitRange(q) { return .range(from: from, to: to) }
        return .revision(q)
    }

    private static func pullRequestNumber(_ q: String) -> Int? {
        if let r = q.range(of: #"/pull/(\d+)"#, options: .regularExpression), q.contains("://") || q.hasPrefix("github.com/") {
            return Int(q[r].dropFirst("/pull/".count))
        }
        var s = Substring(q)
        if s.lowercased().hasPrefix("pr") { s = s.dropFirst(2) }
        s = s.drop { $0 == " " }
        let hashed = s.hasPrefix("#")
        if hashed { s = s.dropFirst() }
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(s), n > 0 else { return nil }
        let marked = hashed || s.count != q.count
        return marked || s.count <= longestBareNumber ? n : nil
    }

    /// The two sides of a `..` written outside any parentheses. A query that combines revsets with
    /// `|`, `&` or `~` at the top level is one revset, not a range.
    private static func splitRange(_ q: String) -> (String, String)? {
        let chars = Array(q)
        var depth = 0
        var split: Int?
        var quote: Character?
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if let open = quote {
                if c == open { quote = nil }
            } else if c == "\"" || c == "'" {
                quote = c
            } else if c == "(" {
                depth += 1
            } else if c == ")" {
                depth -= 1
            } else if depth == 0 {
                if c == "|" || c == "&" || c == "~" { return nil }
                if c == ".", i + 1 < chars.count, chars[i + 1] == ".", split == nil {
                    split = i
                    while i + 1 < chars.count, chars[i + 1] == "." { i += 1 }
                }
            }
            i += 1
        }
        guard let s = split else { return nil }
        var e = s
        while e < chars.count, chars[e] == "." { e += 1 }
        let from = String(chars[..<s]).trimmingCharacters(in: .whitespaces)
        let to = String(chars[e...]).trimmingCharacters(in: .whitespaces)
        return (from, to)
    }

    /// The review this query opens when that follows from its text: a pull request or a range.
    /// A single revision needs the repository to say what it names.
    func directTarget(jj: Bool) -> ReviewTarget? {
        switch self {
        case .pullRequest(let n): .githubPR(n)
        case .range(let from, let to):
            jj ? .jj(from: from.isEmpty ? "trunk()" : from, to: to.isEmpty ? "@" : to)
               : .git(base: from.isEmpty ? "HEAD" : from, head: to.isEmpty ? nil : to)
        case .empty, .revision: nil
        }
    }
}

/// One change or commit the picker lists.
struct ReviewCandidate: Equatable, Sendable, Identifiable {
    /// The jj change id (the commit id when divergent), or a short git commit id.
    var id: String
    var title: String
    /// "2 days", "4 hours".
    var age: String
    var bookmarks: [String] = []
    var isEmpty = false
}

/// What a query turned out to name in the repository.
struct ReviewResolution: Equatable, Sendable {
    var target: ReviewTarget
    /// "Change", "Range", "Commit", "Pull request".
    var kind: String
    /// The identity, shown in code type: a change id, the range as typed, `#123`.
    var name: String
    /// The description, the number of changes, the pull request's title.
    var summary: String
    /// The commits of a range, newest first.
    var commits: [ReviewCandidate] = []
}

enum ReviewResolveResult: Equatable, Sendable {
    case resolved(ReviewResolution)
    case failed(String)
}

/// Asks jj, git and gh what a review query names.
enum ReviewResolver {
    static let separator = "␟"
    static let listLimit = 200

    static let jjTemplate = [
        "if(divergent, commit_id.short(12), change_id.short(8))", "description.first_line()",
        "committer.timestamp().ago()", "bookmarks.join(\" \")", "if(empty, \"empty\")",
    ].joined(separator: " ++ \"\(separator)\" ++ ") + " ++ \"\\n\""

    static func candidates(fromLog out: String) -> [ReviewCandidate] {
        out.split(separator: "\n").compactMap { line in
            let f = line.components(separatedBy: separator)
            guard f.count >= 3, !f[0].isEmpty else { return nil }
            return ReviewCandidate(id: f[0], title: f[1].isEmpty ? "(no description)" : f[1], age: age(f[2]),
                                   bookmarks: f.count > 3 ? f[3].split(separator: " ").map(String.init) : [],
                                   isEmpty: f.count > 4 && f[4] == "empty")
        }
    }

    /// "2 days ago" as "2 days".
    static func age(_ ago: String) -> String {
        let s = ago.trimmingCharacters(in: .whitespaces)
        return s.hasSuffix(" ago") ? String(s.dropLast(4)) : s
    }

    /// The first line of a tool's complaint, without its "Error:" prefix.
    static func complaint(_ r: ShellResult) -> String {
        let line = r.stderr.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? "exit \(r.status)"
        for prefix in ["Error: ", "error: ", "fatal: "] where line.hasPrefix(prefix) { return String(line.dropFirst(prefix.count)) }
        return line
    }

    static func jjLog(_ revset: String, root: URL, limit: Int = listLimit) async -> Result<[ReviewCandidate], ResolveError> {
        let args = ["log", "--no-graph", "--ignore-working-copy", "--color", "never", "--limit", String(limit), "-r", revset, "-T", jjTemplate]
        guard let r = try? await Shell.run("jj", args, cwd: root, timeout: 20) else { return .failure(ResolveError(message: "jj could not be run")) }
        return r.ok ? .success(candidates(fromLog: r.stdout)) : .failure(ResolveError(message: complaint(r)))
    }

    static func gitLog(_ args: [String], root: URL) async -> Result<[ReviewCandidate], ResolveError> {
        let format = ["%h", "%s", "%cr"].joined(separator: separator)
        guard let r = try? await Shell.run("git", ["log", "--format=" + format, "-n", String(listLimit)] + args, cwd: root, timeout: 20) else {
            return .failure(ResolveError(message: "git could not be run"))
        }
        return r.ok ? .success(candidates(fromLog: r.stdout)) : .failure(ResolveError(message: complaint(r)))
    }

    struct ResolveError: Error, Equatable { var message: String }

    static func resolve(_ query: ReviewQuery, vcs: VCSKind, root: URL) async -> ReviewResolveResult {
        switch query {
        case .empty:
            return .failed("")
        case .pullRequest(let n):
            return await pullRequest(n, root: root)
        case .range(let from, let to):
            return vcs == .jj ? await jjRange(from: from, to: to, root: root) : await gitRange(from: from, to: to, root: root)
        case .revision(let rev):
            return vcs == .jj ? await jjRevision(rev, root: root) : await gitRevision(rev, root: root)
        }
    }

    static func changes(_ n: Int, noun: String = "change") -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }

    private static func jjRange(from: String, to: String, root: URL) async -> ReviewResolveResult {
        let f = from.isEmpty ? "trunk()" : from, t = to.isEmpty ? "@" : to
        switch await jjLog("(\(f))..(\(t))", root: root) {
        case .failure(let e): return .failed(e.message)
        case .success(let commits):
            guard !commits.isEmpty else { return .failed("No changes in \(f)..\(t)") }
            let count = changes(commits.count) + (commits.count == listLimit ? " or more" : "")
            return .resolved(ReviewResolution(target: .jj(from: f, to: t), kind: "Range", name: "\(f)..\(t)",
                                              summary: count + (t == "@" ? " · follows @" : ""), commits: commits))
        }
    }

    private static func jjRevision(_ rev: String, root: URL) async -> ReviewResolveResult {
        switch await jjLog(rev, root: root) {
        case .failure(let e): return .failed(e.message)
        case .success(let commits):
            guard let first = commits.first else { return .failed("No revision matches \(rev)") }
            if commits.count == 1 {
                let follows = rev == "@"
                return .resolved(ReviewResolution(target: follows ? .jj(from: "@-", to: "@") : .jj(from: first.id + "-", to: first.id),
                                                  kind: follows ? "Working copy" : "Change", name: first.id,
                                                  summary: first.title + (first.isEmpty ? " · empty" : "")))
            }
            // A revset naming several changes is reviewed from below its single root to its single head.
            guard case .success(let heads) = await jjLog("heads(\(rev))", root: root, limit: 2),
                  case .success(let bases) = await jjLog("roots(\(rev))-", root: root, limit: 2),
                  heads.count == 1, bases.count == 1 else {
                return .failed("\(changes(commits.count)) that do not form one line; type a range as a..b")
            }
            return .resolved(ReviewResolution(target: .jj(from: bases[0].id, to: heads[0].id), kind: "Range",
                                              name: "\(bases[0].id)..\(heads[0].id)", summary: changes(commits.count), commits: commits))
        }
    }

    private static func gitRevision(_ rev: String, root: URL) async -> ReviewResolveResult {
        switch await gitLog(["-1", rev, "--"], root: root) {
        case .failure(let e): return .failed(e.message)
        case .success(let commits):
            guard let c = commits.first else { return .failed("No commit matches \(rev)") }
            return .resolved(ReviewResolution(target: .git(base: c.id + "^", head: c.id), kind: "Commit", name: c.id, summary: c.title))
        }
    }

    /// A git range is reviewed from where its head left its base, as a pull request would be.
    private static func gitRange(from: String, to: String, root: URL) async -> ReviewResolveResult {
        let f = from.isEmpty ? "HEAD" : from, head = to.isEmpty ? "HEAD" : to
        guard let mb = try? await Shell.run("git", ["merge-base", f, head], cwd: root, timeout: 20) else { return .failed("git could not be run") }
        guard mb.ok else { return .failed(mb.stderr.isEmpty ? "No common ancestor of \(f) and \(head)" : complaint(mb)) }
        let base = String(mb.stdout.trimmingCharacters(in: .whitespacesAndNewlines).prefix(12))
        switch await gitLog([base + ".." + head, "--"], root: root) {
        case .failure(let e): return .failed(e.message)
        case .success(let commits):
            let tree = to.isEmpty ? " · and the working tree" : ""
            guard !commits.isEmpty || to.isEmpty else { return .failed("No commits in \(f)..\(head)") }
            return .resolved(ReviewResolution(target: .git(base: base, head: to.isEmpty ? nil : to), kind: "Range",
                                              name: "\(f)..\(to)", summary: changes(commits.count, noun: "commit") + tree, commits: commits))
        }
    }

    private static func pullRequest(_ n: Int, root: URL) async -> ReviewResolveResult {
        guard Shell.which("gh") != nil else { return .failed("gh CLI not found") }
        guard let r = try? await Shell.run("gh", ["pr", "view", String(n), "--json", "number,title,author,state,isDraft"], cwd: root, timeout: 30) else {
            return .failed("gh could not be run")
        }
        guard r.ok else {
            return .failed(r.stderr.contains("Could not resolve to a PullRequest") ? "No pull request #\(n) in this repository" : complaint(r))
        }
        guard let summary = pullRequestSummary(json: r.stdout) else { return .failed("gh returned no pull request for #\(n)") }
        return .resolved(ReviewResolution(target: .githubPR(n), kind: "Pull request", name: "#\(n)", summary: summary))
    }

    /// "Title · author · merged" from `gh pr view --json number,title,author,state,isDraft`.
    static func pullRequestSummary(json: String) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], let title = obj["title"] as? String else { return nil }
        var parts = [title]
        if let login = (obj["author"] as? [String: Any])?["login"] as? String { parts.append(login) }
        let state = (obj["state"] as? String ?? "").lowercased()
        if obj["isDraft"] as? Bool == true { parts.append("draft") } else if !state.isEmpty, state != "open" { parts.append(state) }
        return parts.joined(separator: " · ")
    }
}

/// A review opened earlier in this repository.
struct RecentReview: Codable, Equatable, Sendable {
    var target: ReviewTarget
    var title: String
    var at: Date
}

/// The reviews opened in a repository, newest first, kept in its support folder.
enum ReviewRecents {
    static let limit = 12

    static func url(for root: URL) -> URL { AppPaths.support(for: root).appendingPathComponent("recent-reviews.json") }

    static func load(root: URL) -> [RecentReview] {
        guard let d = try? Data(contentsOf: url(for: root)) else { return [] }
        return (try? JSONDecoder().decode([RecentReview].self, from: d)) ?? []
    }

    /// `list` with `target` moved to the front. An empty title keeps the one already recorded.
    static func adding(_ target: ReviewTarget, title: String, at: Date, to list: [RecentReview]) -> [RecentReview] {
        let known = list.first { $0.target == target }?.title ?? ""
        let entry = RecentReview(target: target, title: title.isEmpty ? known : title, at: at)
        return Array(([entry] + list.filter { $0.target != target }).prefix(limit))
    }

    static func record(_ target: ReviewTarget, title: String, root: URL) {
        let list = adding(target, title: title, at: Date(), to: load(root: root))
        if let d = try? JSONEncoder().encode(list) { try? d.write(to: url(for: root), options: .atomic) }
    }
}
