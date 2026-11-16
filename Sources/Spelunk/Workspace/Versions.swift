import Foundation

/// Which text of a file the editor shows, for the version chip in the breadcrumb.
struct VersionInfo {
    enum Kind { case workingCopy, after, before, other }
    var kind: Kind
    var title: String
    /// Set when the active review has its own version of this file and the editor is not showing it.
    var notReviewed: String?
    var help: String
    /// Every version of the file that can be opened from here, the open one included.
    var versions: [Version] = []

    struct Version: Identifiable {
        var id: String { label }
        var label: String
        /// The commit the version is read at, or where else it comes from.
        var detail: String
        var current = false
        var open: @MainActor () -> Void
    }
}

extension FileDiff {
    /// The line of the other version that stands where `line` does: the same line outside the
    /// file's hunks, and inside one the nearest line above that both versions have. Zero-based.
    func counterpart(of line: Int, fromOld: Bool) -> Int {
        var delta = 0
        for h in hunks {
            let start = (fromOld ? h.oldStart : h.newStart) - 1
            let count = fromOld ? h.oldCount : h.newCount
            if line < start { break }
            if line < start + count {
                let shared = h.lines.last { l in
                    guard let own = fromOld ? l.oldLine : l.newLine else { return false }
                    return own <= line && l.oldLine != nil && l.newLine != nil
                }
                if let shared, let other = fromOld ? shared.newLine : shared.oldLine { return other }
                return max(0, (fromOld ? h.newStart : h.oldStart) - 1)
            }
            delta = fromOld ? (h.newStart + h.newCount) - (h.oldStart + h.oldCount) : (h.oldStart + h.oldCount) - (h.newStart + h.newCount)
        }
        return max(0, line + delta)
    }
}

extension Workspace {
    /// The review whose Before or After `doc` is: the active one first, then the others open.
    func owningReview(of doc: SourceDocument) -> ReviewSession? {
        guard !doc.isWorkingCopy else { return nil }
        let all = [review].compactMap { $0 } + [workingReview].compactMap { $0 } + pinnedReviews
        return all.first { doc.version == (doc.side == .old ? $0.baseVersion : $0.headVersion) }
    }

    /// Opens `f`'s Before or After version in `r` at the line that matches the caret's. In the
    /// active review that side becomes the one hunks open in.
    private func showSide(_ r: ReviewSession, _ side: ReviewSession.Side, of f: FileDiff) {
        let path = side == .old ? f.oldPath : f.newPath
        var line = cursor?.line ?? 0
        if let d = document, (d.side == .old) != (side == .old), d.path == (d.side == .old ? f.oldPath : f.newPath) {
            line = f.counterpart(of: line, fromOld: d.side == .old)
        }
        if r === review {
            if side == .old { showBeforeSide() } else { reviewSide = .after }
        }
        let gen = beginNavigation(.manual)
        if side == .new && r.afterIsWorkingCopy {
            open(CodeLocation(path: path, range: SourceRange(line: line)), generation: gen)
            return
        }
        Task {
            guard let d = await r.document(path, side: side) else { statusMessage = "\(path) is not in \(r.shortLabel)"; return }
            show(d, line: line, generation: gen)
        }
    }

    var versionInfo: VersionInfo? {
        guard let doc = document else { return nil }
        let path = doc.path
        func short(_ v: CodeVersion) -> String {
            if case .revision(let c) = v { return String(c.prefix(8)) }
            return "on disk"
        }
        func openWorkingCopy(_ path: String) {
            if review.map({ r in r.files.contains { $0.newPath == path } }) ?? false { reviewSide = .after }
            open(CodeLocation(path: path, range: SourceRange(line: cursor?.line ?? 0)), reason: .manual)
        }
        /// The Before and After entries of `r`'s change to a file.
        func sides(_ r: ReviewSession, _ f: FileDiff, current: ReviewSession.Side?) -> [VersionInfo.Version] {
            let name = r.tracksWorkingCopy ? "working copy changes" : r.shortLabel
            var out: [VersionInfo.Version] = []
            if f.status != .added {
                out.append(.init(label: "Before · \(name)", detail: short(r.baseVersion), current: current == .old) { [weak self] in self?.showSide(r, .old, of: f) })
            }
            if f.status != .deleted {
                out.append(.init(label: r.afterIsWorkingCopy ? "After · working copy" : "After · \(name)", detail: short(r.headVersion),
                                 current: current == .new) { [weak self] in self?.showSide(r, .new, of: f) })
            }
            return out
        }

        if doc.isWorkingCopy {
            var info = VersionInfo(kind: .workingCopy, title: "Working copy", help: "The file as it is on disk.")
            // A fixed review shows its own After; the working copy may differ from it.
            if let r = review, !r.afterIsWorkingCopy, let f = r.files.first(where: { $0.newPath == path || $0.oldPath == path }) {
                info.notReviewed = "not \(r.shortLabel)'s version"
                info.help = "The file as it is on disk, not as \(r.shortLabel) has it. Its hunks are not shown here."
                info.versions = sides(r, f, current: nil) + [.init(label: "Working copy", detail: "on disk", current: true) {}]
            } else if let r = review, r.afterIsWorkingCopy, let f = r.files.first(where: { $0.newPath == path }) {
                info.help = "The file as it is on disk, which is the After side of \(r.tracksWorkingCopy ? "the working copy's changes" : r.shortLabel)."
                info.versions = sides(r, f, current: .new)
            }
            return info
        }

        let commit = short(doc.version)
        guard let r = owningReview(of: doc) else {
            return VersionInfo(kind: .other, title: "Revision \(commit)", help: "The file at commit \(commit).",
                               versions: [.init(label: "Revision \(commit)", detail: "", current: true) {},
                                          .init(label: "Working copy", detail: "on disk") { openWorkingCopy(path) }])
        }
        let isBefore = doc.side == .old
        let name = r.tracksWorkingCopy ? "working copy changes" : r.shortLabel
        var info = VersionInfo(kind: isBefore ? .before : .after,
                               title: (isBefore ? "Before · " : "After · ") + name + " \(commit)",
                               help: isBefore ? "The file before \(name), at commit \(commit)." : "The file as \(name) has it, at commit \(commit).")
        if r !== review { info.help += " That review is open but not the one shown in the toolbar." }
        let f = r.files.first { (isBefore ? $0.oldPath : $0.newPath) == path }
        if let f { info.versions = sides(r, f, current: isBefore ? .old : .new) }
        let livePath = isBefore ? (f?.newPath ?? path) : path
        if !r.afterIsWorkingCopy, FileManager.default.fileExists(atPath: root.appendingPathComponent(livePath).path) {
            info.versions.append(.init(label: "Working copy", detail: "on disk") { openWorkingCopy(livePath) })
        }
        return info
    }
}
