import Foundation

/// A line from the other side of a diff, shown inline but not part of the file.
struct PhantomLine: Hashable, Sendable {
    var kind: DiffLineKind
    /// Zero-based line number in the other side's file.
    var otherLine: Int
    var text: String
    /// Highlighting from the other side's parse, relative to the line start.
    var tokens: [Token]

    static func == (a: PhantomLine, b: PhantomLine) -> Bool { a.kind == b.kind && a.otherLine == b.otherLine && a.text == b.text }
    func hash(into h: inout Hasher) { h.combine(kind); h.combine(otherLine); h.combine(text) }
}

extension Token: Equatable {
    static func == (a: Token, b: Token) -> Bool { a.range == b.range && a.kind == b.kind }
}

extension SourceDocument {
    /// The highlighting of one line, with ranges relative to the line's start; empty past the end
    /// of the file.
    func lineTokens(_ line: Int) -> [Token] {
        guard line >= 0, line < lines.lineCount else { return [] }
        let range = lines.lineRange(line)
        let all = syntax.tokens
        // Tokens are sorted by start: find the first starting at or after the line, then step
        // back over earlier tokens that may span into it (multi-line strings and comments).
        var lo = 0, hi = all.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if all[mid].range.location < range.location { lo = mid + 1 } else { hi = mid }
        }
        var i = lo
        while i > 0, lo - i < 64 { i -= 1 }
        var out: [Token] = []
        while i < all.count, all[i].range.location < NSMaxRange(range) {
            let t = all[i]
            i += 1
            guard NSMaxRange(t.range) > range.location else { continue }
            let start = max(t.range.location, range.location)
            let end = min(NSMaxRange(t.range), NSMaxRange(range))
            out.append(Token(range: NSRange(location: start - range.location, length: end - start), kind: t.kind))
        }
        return out
    }
}

/// What the editor shows: the document with phantom lines interleaved, plus the mapping between
/// display positions and positions in the real document. Without phantoms it is the identity.
final class DisplayDoc {
    enum Entry {
        case real(Int)
        case phantom(PhantomLine)
        /// Blank space reserved for an embedded view (a review thread or comment composer).
        case block(id: String, index: Int)
        /// One line standing for folded real lines.
        case fold(ClosedRange<Int>)
    }

    /// An embedded view after a real line, `lines` display lines tall.
    struct Block: Hashable {
        var id: String
        /// The zero-based line the block follows: a real line, or with `otherSide` the other version's
        /// line shown inline as a phantom.
        var afterLine: Int
        var lines: Int
        var otherSide = false
    }

    let doc: SourceDocument
    let text: String
    let ns: NSString
    let lines: LineIndex
    let entries: [Entry]
    /// Display line of each real line.
    let realToDisplay: [Int]
    let hasPhantoms: Bool
    let fingerprint: Int

    /// Display line ranges of blocks, by id.
    let blockLines: [String: Range<Int>]
    /// Per real line, whether a fold hides it; empty without folds.
    let hiddenLines: [Bool]

    func isFolded(_ real: Int) -> Bool { real < hiddenLines.count && hiddenLines[real] }

    init(doc: SourceDocument, phantoms: [Int: [PhantomLine]], blocks: [Block] = [], folds: [ClosedRange<Int>] = []) {
        self.doc = doc
        hasPhantoms = !phantoms.isEmpty || !blocks.isEmpty || !folds.isEmpty
        let count = doc.lines.lineCount
        var hidden = [Bool]()
        if !folds.isEmpty {
            hidden = Array(repeating: false, count: count)
            for f in folds where f.upperBound < count { for l in f { hidden[l] = true } }
        }
        hiddenLines = hidden
        guard hasPhantoms else {
            text = doc.text
            ns = doc.ns
            lines = doc.lines
            entries = (0..<doc.lines.lineCount).map { .real($0) }
            realToDisplay = Array(0..<doc.lines.lineCount)
            fingerprint = 0
            blockLines = [:]
            return
        }
        let blocksAfter = Dictionary(grouping: blocks.filter { !$0.otherSide }, by: \.afterLine)
        let blocksAfterOther = Dictionary(grouping: blocks.filter(\.otherSide), by: \.afterLine)
        var blockRanges: [String: Range<Int>] = [:]
        var out: [String] = []
        var entries: [Entry] = []
        var map: [Int] = []
        func emit(_ bs: [Block]?) {
            for b in bs ?? [] {
                let start = entries.count
                for i in 0..<max(1, b.lines) {
                    out.append("")
                    entries.append(.block(id: b.id, index: i))
                }
                blockRanges[b.id] = start..<entries.count
            }
        }
        let foldAt = Dictionary(folds.filter { $0.upperBound < count }.map { ($0.lowerBound, $0) }, uniquingKeysWith: { a, _ in a })
        var line = 0
        while line <= count {
            if let f = foldAt[line] {
                // Everything inside the fold maps to its placeholder; embedded views follow it.
                let at = entries.count
                let indent = doc.lineText(line).prefix { $0 == " " || $0 == "\t" }
                out.append("\(indent)⋯ \(f.count) lines")
                entries.append(.fold(f))
                for _ in f { map.append(at) }
                for l in f { emit(blocksAfter[l]) }
                line = f.upperBound + 1
                continue
            }
            defer { line += 1 }
            for p in phantoms[line] ?? [] {
                out.append(p.text)
                entries.append(.phantom(p))
                emit(blocksAfterOther[p.otherLine])
            }
            guard line < count else { break }
            map.append(entries.count)
            out.append(doc.lineText(line))
            entries.append(.real(line))
            emit(blocksAfter[line])
        }
        text = out.joined(separator: "\n")
        ns = text as NSString
        lines = LineIndex(ns)
        self.entries = entries
        realToDisplay = map
        var h = Hasher()
        for k in phantoms.keys.sorted() { h.combine(k); h.combine(phantoms[k]!) }
        for b in blocks.sorted(by: { $0.id < $1.id }) { h.combine(b) }
        for f in folds { h.combine(f.lowerBound); h.combine(f.upperBound) }
        fingerprint = h.finalize()
        blockLines = blockRanges
    }

    func displayLine(_ real: Int) -> Int { realToDisplay.isEmpty ? 0 : realToDisplay[max(0, min(real, realToDisplay.count - 1))] }

    func displayOffset(_ p: SourcePos) -> Int { lines.offset(of: SourcePos(line: displayLine(p.line), col: p.col)) }

    func displayRange(_ r: SourceRange) -> NSRange {
        let a = displayOffset(r.start), b = displayOffset(r.end)
        return NSRange(location: a, length: max(0, b - a))
    }

    /// Display offset of a character offset in the real document.
    func displayOffset(realOffset: Int) -> Int {
        guard hasPhantoms else { return realOffset }
        return displayOffset(doc.lines.position(of: realOffset))
    }

    /// The real position under a display position; nil on a phantom line.
    func realPos(_ display: SourcePos) -> SourcePos? {
        guard display.line < entries.count else { return nil }
        if case .real(let l) = entries[display.line] { return SourcePos(line: l, col: display.col) }
        return nil
    }

    func entry(_ displayLine: Int) -> Entry? { displayLine < entries.count ? entries[displayLine] : nil }
}
