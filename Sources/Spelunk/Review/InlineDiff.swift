import Foundation

/// Word- and token-level diff spans for paired removed/added lines within a hunk.
struct HunkInlineDiff: Sendable, Equatable {
    /// Changed UTF-16 ranges per zero-based old-file line number.
    var removed: [Int: [NSRange]] = [:]
    /// Changed UTF-16 ranges per zero-based new-file line number.
    var added: [Int: [NSRange]] = [:]

    var isEmpty: Bool { removed.isEmpty && added.isEmpty }
}

enum InlineDiff {
    /// Maximum lines in one side of a replacement block before skipping pairing.
    private static let maxBlockLines = 32
    /// Maximum tokens per line for LCS diffing.
    private static let maxTokens = 256

    static func forFile(_ file: FileDiff) -> HunkInlineDiff {
        var out = HunkInlineDiff()
        for h in file.hunks {
            let sub = forHunk(h)
            for (k, v) in sub.removed { out.removed[k] = v }
            for (k, v) in sub.added { out.added[k] = v }
        }
        return out
    }

    static func forHunk(_ hunk: Hunk) -> HunkInlineDiff {
        var out = HunkInlineDiff()
        var removedRun: [DiffLine] = []
        var addedRun: [DiffLine] = []

        func flush() {
            defer {
                removedRun.removeAll(keepingCapacity: true)
                addedRun.removeAll(keepingCapacity: true)
            }
            guard !removedRun.isEmpty, !addedRun.isEmpty,
                  removedRun.count <= maxBlockLines, addedRun.count <= maxBlockLines else { return }

            let pairs = pairLines(removed: removedRun, added: addedRun)
            for (r, a) in pairs {
                let (oldRanges, newRanges) = diffLines(r.text, a.text)
                if !oldRanges.isEmpty, let ol = r.oldLine { out.removed[ol] = oldRanges }
                if !newRanges.isEmpty, let nl = a.newLine { out.added[nl] = newRanges }
            }
        }

        for line in hunk.lines {
            switch line.kind {
            case .removed:
                if !addedRun.isEmpty { flush() }
                removedRun.append(line)
            case .added:
                addedRun.append(line)
            case .context:
                if !removedRun.isEmpty || !addedRun.isEmpty { flush() }
            }
        }
        flush()
        return out
    }

    /// Pairs removed and added lines inside a single contiguous replacement block.
    private static func pairLines(removed: [DiffLine], added: [DiffLine]) -> [(DiffLine, DiffLine)] {
        if removed.count == added.count {
            return zip(removed, added).map { ($0, $1) }
        }
        // Monotonic DP maximizing similarity between paired lines when counts differ.
        let m = removed.count, n = added.count
        let rToks = removed.map { tokenize($0.text).map(\.text) }
        let aToks = added.map { tokenize($0.text).map(\.text) }
        var sim = Array(repeating: Array(repeating: 0.0, count: n), count: m)
        for i in 0..<m {
            for j in 0..<n {
                sim[i][j] = similarity(rToks[i], aToks[j])
            }
        }
        var dp = Array(repeating: Array(repeating: 0.0, count: n + 1), count: m + 1)
        for i in stride(from: m - 1, through: 0, by: -1) {
            for j in stride(from: n - 1, through: 0, by: -1) {
                var best = max(dp[i + 1][j], dp[i][j + 1])
                if sim[i][j] >= 0.30 {
                    best = max(best, sim[i][j] + dp[i + 1][j + 1])
                }
                dp[i][j] = best
            }
        }
        var pairs: [(DiffLine, DiffLine)] = []
        var i = 0, j = 0
        while i < m && j < n {
            if sim[i][j] >= 0.30, dp[i][j] == sim[i][j] + dp[i + 1][j + 1] {
                pairs.append((removed[i], added[j]))
                i += 1; j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return pairs
    }

    private struct Piece {
        var text: String
        var range: NSRange
        var isWhitespace: Bool
    }

    /// Computes merged UTF-16 changed ranges for a single pair of lines.
    /// Returns empty arrays when the lines are identical or almost completely rewritten.
    static func diffLines(_ old: String, _ new: String) -> (old: [NSRange], new: [NSRange]) {
        guard old != new else { return ([], []) }
        let a = tokenize(old)
        let b = tokenize(new)
        guard !a.isEmpty, !b.isEmpty else { return ([], []) }

        // Trim common prefix and suffix tokens first.
        var prefix = 0
        while prefix < a.count && prefix < b.count && a[prefix].text == b[prefix].text { prefix += 1 }
        var suffix = 0
        while suffix < (a.count - prefix) && suffix < (b.count - prefix)
                && a[a.count - 1 - suffix].text == b[b.count - 1 - suffix].text {
            suffix += 1
        }

        let aMid = Array(a[prefix..<(a.count - suffix)])
        let bMid = Array(b[prefix..<(b.count - suffix)])

        var oldChanged: [NSRange] = []
        var newChanged: [NSRange] = []

        if aMid.isEmpty {
            newChanged = merge(bMid.map(\.range))
        } else if bMid.isEmpty {
            oldChanged = merge(aMid.map(\.range))
        } else if aMid.count <= maxTokens && bMid.count <= maxTokens {
            let (keepA, keepB) = lcsMatches(aMid.map(\.text), bMid.map(\.text))
            oldChanged = merge(aMid.enumerated().compactMap { keepA[$0.offset] ? nil : $0.element.range })
            newChanged = merge(bMid.enumerated().compactMap { keepB[$0.offset] ? nil : $0.element.range })
        } else {
            // Very long lines: highlight the differing middle span.
            oldChanged = [unionRange(aMid.map(\.range))]
            newChanged = [unionRange(bMid.map(\.range))]
        }

        // Suppress emphasis when nearly the entire non-whitespace content changed; the whole-line
        // diff tint already communicates a full rewrite cleanly.
        let oldContent = nonWhitespaceLength(a)
        let newContent = nonWhitespaceLength(b)
        let oldChangedLen = changedNonWhitespaceLength(a, ranges: oldChanged)
        let newChangedLen = changedNonWhitespaceLength(b, ranges: newChanged)
        if oldContent > 0 && newContent > 0 {
            let oldRatio = Double(oldChangedLen) / Double(oldContent)
            let newRatio = Double(newChangedLen) / Double(newContent)
            if oldRatio > 0.72 && newRatio > 0.72 { return ([], []) }
        }

        return (oldChanged, newChanged)
    }

    /// Splits a line into alphanumeric words, whitespace runs, and individual punctuation characters.
    private static func tokenize(_ s: String) -> [Piece] {
        let ns = s as NSString
        let len = ns.length
        guard len > 0 else { return [] }
        var out: [Piece] = []
        var i = 0

        func classify(_ c: unichar) -> Int {
            if c == 32 || c == 9 { return 1 } // whitespace
            if (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c > 127 { return 2 } // word
            return 0 // single punctuation / underscore
        }

        while i < len {
            let cls = classify(ns.character(at: i))
            let start = i
            if cls == 0 {
                i += 1
            } else {
                i += 1
                while i < len && classify(ns.character(at: i)) == cls { i += 1 }
            }
            let r = NSRange(location: start, length: i - start)
            out.append(Piece(text: ns.substring(with: r), range: r, isWhitespace: cls == 1))
        }
        return out
    }

    private static func similarity(_ a: [String], _ b: [String]) -> Double {
        let aw = a.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let bw = b.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !aw.isEmpty, !bw.isEmpty else { return 0 }
        var counts: [String: Int] = [:]
        for t in aw { counts[t, default: 0] += 1 }
        var shared = 0
        for t in bw {
            if let c = counts[t], c > 0 {
                shared += 1
                counts[t] = c - 1
            }
        }
        return Double(2 * shared) / Double(aw.count + bw.count)
    }

    private static func lcsMatches(_ a: [String], _ b: [String]) -> ([Bool], [Bool]) {
        let m = a.count, n = b.count
        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in stride(from: m - 1, through: 0, by: -1) {
            for j in stride(from: n - 1, through: 0, by: -1) {
                if a[i] == b[j] {
                    dp[i][j] = dp[i + 1][j + 1] + 1
                } else {
                    dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }
        var keepA = Array(repeating: false, count: m)
        var keepB = Array(repeating: false, count: n)
        var i = 0, j = 0
        while i < m && j < n {
            if a[i] == b[j] {
                keepA[i] = true
                keepB[j] = true
                i += 1; j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return (keepA, keepB)
    }

    private static func merge(_ ranges: [NSRange]) -> [NSRange] {
        var out: [NSRange] = []
        for r in ranges where r.length > 0 {
            if let last = out.last, NSMaxRange(last) == r.location {
                out[out.count - 1] = NSRange(location: last.location, length: last.length + r.length)
            } else {
                out.append(r)
            }
        }
        return out
    }

    private static func unionRange(_ ranges: [NSRange]) -> NSRange {
        guard let first = ranges.first, let last = ranges.last else { return NSRange(location: 0, length: 0) }
        return NSRange(location: first.location, length: NSMaxRange(last) - first.location)
    }

    private static func nonWhitespaceLength(_ pieces: [Piece]) -> Int {
        pieces.reduce(0) { $0 + ($1.isWhitespace ? 0 : $1.range.length) }
    }

    private static func changedNonWhitespaceLength(_ pieces: [Piece], ranges: [NSRange]) -> Int {
        guard !ranges.isEmpty else { return 0 }
        var total = 0
        for p in pieces where !p.isWhitespace {
            if ranges.contains(where: { NSIntersectionRange($0, p.range).length > 0 }) {
                total += p.range.length
            }
        }
        return total
    }
}
