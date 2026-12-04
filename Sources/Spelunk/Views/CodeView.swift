import AppKit
import SwiftUI

/// Read-only source view on TextKit 1 with a line-number / diff / marker gutter.
struct CodeView: NSViewRepresentable {
    let ws: Workspace
    let document: SourceDocument
    /// The split view's old-side pane: shows `document` as given, follows the main editor's scrolling,
    /// and does not drive navigation.
    var secondary = false

    func makeCoordinator() -> Coordinator { Coordinator(ws: ws, secondary: secondary) }

    /// Fill whatever space is offered; the Auto Layout fitting size of the scroll view tracks its document.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 400, height: proposal.height ?? 400)
    }

    func makeNSView(context: Context) -> NSView {
        let storage = NSTextStorage()
        let layout = CodeLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        container.widthTracksTextView = false
        layout.addTextContainer(container)
        let tv = SourceTextView(frame: .zero, textContainer: container)
        tv.coordinator = context.coordinator
        // Editable so the insertion point shows and moves with the keyboard; every edit is refused
        // in `shouldChangeText`, so the text never changes.
        tv.isEditable = true
        tv.allowsUndo = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isGrammarCheckingEnabled = false
        // The text is read-only, so Writing Tools' rewrite offers on a selection have nothing to act on.
        tv.writingToolsBehavior = .none
        tv.insertionPointColor = NSColor.controlAccentColor
        tv.delegate = context.coordinator
        tv.isSelectable = true
        tv.isRichText = false
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.drawsBackground = true
        tv.backgroundColor = Theme.background
        tv.textContainerInset = NSSize(width: 8, height: 8)
        tv.isHorizontallyResizable = true
        tv.isVerticallyResizable = true
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        tv.autoresizingMask = [.width]
        tv.selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor]
        layout.allowsNonContiguousLayout = true

        let scroll = NSScrollView()
        scroll.documentView = tv
        scroll.hasVerticalScroller = true
        // Wide lines still scroll with the trackpad; an overlay horizontal scroller would cover the last line.
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.background
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets()
        let gutter = GutterView(textView: tv, coordinator: context.coordinator)
        scroll.contentInsets = NSEdgeInsets(top: 0, left: gutter.thickness, bottom: 0, right: 0)
        let host = NSView()
        host.clipsToBounds = true
        for o in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            host.setContentHuggingPriority(.defaultLow, for: o)
            host.setContentCompressionResistancePriority(.defaultLow, for: o)
        }
        scroll.translatesAutoresizingMaskIntoConstraints = false
        gutter.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(scroll)
        host.addSubview(gutter)
        let minimap = MinimapView(textView: tv, coordinator: context.coordinator)
        minimap.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(minimap)
        let mapWidth = minimap.widthAnchor.constraint(equalToConstant: secondary || !Prefs.minimap ? 0 : CGFloat(Prefs.minimapWidth))
        context.coordinator.minimapWidth = mapWidth
        NSLayoutConstraint.activate([
            minimap.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            minimap.topAnchor.constraint(equalTo: host.topAnchor),
            minimap.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            mapWidth,
            scroll.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: minimap.leadingAnchor),
            scroll.topAnchor.constraint(equalTo: host.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            gutter.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            gutter.topAnchor.constraint(equalTo: host.topAnchor),
            gutter.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            gutter.widthAnchor.constraint(equalToConstant: gutter.thickness),
        ])
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(gutter, selector: #selector(GutterView.redraw), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        NotificationCenter.default.addObserver(minimap, selector: #selector(MinimapView.redraw), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        context.coordinator.minimap = minimap
        context.coordinator.textView = tv
        context.coordinator.hover.textView = tv
        if !secondary { context.coordinator.vim = VimController(textView: tv) }
        context.coordinator.gutter = gutter
        context.coordinator.observeScrolling(scroll.contentView)
        return host
    }

    func updateNSView(_ container: NSView, context: Context) {
        let c = context.coordinator
        c.ws = ws
        // Read the document from the workspace: SwiftUI may call this with a stale struct when only
        // workspace state (such as the reveal counter) changed.
        let document = secondary ? self.document : (ws.document ?? self.document)
        guard let tv = c.textView else { return }
        let phantoms = secondary ? [:] : ws.phantomLines(for: document)
        let specs = secondary ? [] : ws.inlineBlocks(for: document)
        c.blockSpecs = specs
        c.foldRanges = secondary ? [] : ws.foldedRanges(for: document)
        c.foldHeaders = secondary ? [:] : ws.foldHeaders(for: document)
        let display = DisplayDoc(doc: document, phantoms: phantoms, blocks: c.blocks(for: specs), folds: c.foldRanges)
        let styleChanged = c.styleVersion != ws.styleVersion
        if c.documentID != document.id {
            // A new instance of the file already shown (a review reload, or the file edited on disk)
            // keeps the scroll position and caret.
            let previous = c.document
            let same = previous.map { $0.path == document.path && $0.version == document.version && $0.side == document.side } ?? false
            let shift = same && previous?.text != document.text ? previous.map { LineShift(old: $0.text, new: document.text) } : nil
            c.documentID = document.id
            c.document = document
            c.display = display
            c.styleVersion = ws.styleVersion
            c.load(display, into: tv, keepScroll: same, shift: shift)
        } else if c.display?.fingerprint != display.fingerprint || styleChanged {
            // Same file, different inline diff (live refresh or toggled) or typography change: keep the scroll position.
            c.display = display
            c.styleVersion = ws.styleVersion
            c.load(display, into: tv, keepScroll: true)
        }
        if ws.palette != nil { c.hover.hide() }
        c.diffMarkers = ws.diffMarkers(for: document)
        c.inlineDiffs = ws.inlineDiffs(for: document)
        c.changeBars = secondary ? [:] : ws.changeBars(for: document)
        c.diagnostics = !secondary && document.isWorkingCopy ? (ws.clippy.byFile[document.path] ?? []) : []
        let markers = secondary ? (badges: [Int: Int](), pills: [Int: Int]()) : ws.pathMarkers(for: document)
        c.stepBadges = markers.badges
        c.stepPills = markers.pills
        c.currentStepLine = ws.traces.currentStep.flatMap { i in ws.traces.active?.steps[safe: i] }.flatMap { $0.location.path == document.path ? $0.location.line : nil }
        tv.needsDisplay = true
        c.traceLines = secondary ? [] : Set((ws.traces.active?.steps ?? []).filter { $0.location.path == document.path }.map(\.location.line))
        c.bookmarkedLines = secondary ? [] : Set((ws.traces.marks?.steps ?? []).filter { $0.location.path == document.path && ($0.location.version ?? .workingCopy) == document.version }.map(\.location.line))
        c.commentLines = secondary ? [:] : ws.commentLines(for: document)
        if secondary {
            c.applyBackgrounds(selection: nil, highlights: [])
            if c.revealToken != ws.splitRevealRequest {
                c.revealToken = ws.splitRevealRequest
                c.reveal(SourceRange(line: ws.splitRevealLine))
            }
        } else {
            c.applyBackgrounds(selection: ws.selection, highlights: ws.highlightRanges)
            if c.revealToken != ws.revealRequest {
                c.revealToken = ws.revealRequest
                if let sel = ws.selection { c.reveal(sel); c.placeCaret(sel) }
            }
        }
        c.layoutBlocks()
        if !secondary, let display = c.display, let r = ws.review, ws.reviewedFile(document) != nil {
            // Regions change with the display, the selection and the tiers.
            let key = "\(document.id)|\(display.fingerprint)|\(ws.selectedHunkID ?? "")|\(r.files.count)|\(r.llm.count)|\(r.analyses.count)"
            if c.hunkRegionsKey != key {
                c.hunkRegionsKey = key
                c.hunkRegions = c.computeHunkRegions(ws: ws, document: document, display: display)
            }
        } else {
            c.hunkRegions = []
            c.hunkRegionsKey = ""
        }
        let width: CGFloat = secondary || !Prefs.minimap ? 0 : CGFloat(Prefs.minimapWidth)
        if c.minimapWidth?.constant != width { c.minimapWidth?.constant = width }
        c.gutter?.needsDisplay = true
        c.minimap?.needsDisplay = true
    }

    static func dismantleNSView(_ container: NSView, coordinator: Coordinator) {
        coordinator.stopProgressiveLayout()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        /// Embedded views (threads, composer) and the display lines reserved for each.
        var blockSpecs: [(id: String, afterLine: Int, otherSide: Bool)] = []
        var foldRanges: [ClosedRange<Int>] = []
        /// The display last loaded into the text view.
        private var shown: DisplayDoc?
        private var blockHeights: [String: Int] = [:]
        private var hosts: [String: NSHostingController<InlineBlockView>] = [:]
        static let blockWidth: CGFloat = 680

        func blocks(for specs: [(id: String, afterLine: Int, otherSide: Bool)]) -> [DisplayDoc.Block] {
            specs.map { DisplayDoc.Block(id: $0.id, afterLine: $0.afterLine, lines: blockHeights[$0.id] ?? 3, otherSide: $0.otherSide) }
        }

        private var lineHeight: CGFloat {
            guard let tv = textView, let lm = tv.layoutManager, lm.numberOfGlyphs > 0 else { return 18 }
            return lm.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).height
        }

        /// Places a hosting view over each block's reserved lines; if a view needs a different
        /// number of lines than reserved, reserves again and reloads (keeping the scroll position).
        func layoutBlocks() {
            guard let tv = textView, let lm = tv.layoutManager, let display, let doc = document else { return }
            let ids = Set(blockSpecs.map(\.id))
            for (id, h) in hosts where !ids.contains(id) { h.view.removeFromSuperview(); hosts[id] = nil }
            let lh = lineHeight
            var changed = false
            for spec in blockSpecs {
                let host = hosts[spec.id] ?? {
                    let h = NSHostingController(rootView: InlineBlockView(ws: ws, id: spec.id))
                    h.sizingOptions = []
                    hosts[spec.id] = h
                    tv.addSubview(h.view)
                    return h
                }()
                host.rootView = InlineBlockView(ws: ws, id: spec.id)
                let size = host.sizeThatFits(in: CGSize(width: Self.blockWidth, height: 2000))
                let needed = max(1, Int(ceil((size.height + 8) / lh)))
                if blockHeights[spec.id] != needed { blockHeights[spec.id] = needed; changed = true }
                guard let range = display.blockLines[spec.id], range.lowerBound < display.lines.lineCount else { host.view.isHidden = true; continue }
                let off = display.lines.starts[range.lowerBound]
                let g = lm.glyphIndexForCharacter(at: min(off, max(0, display.ns.length - 1)))
                let rect = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
                host.view.isHidden = false
                host.view.frame = NSRect(x: tv.textContainerInset.width + 28, y: rect.minY + tv.textContainerInset.height + 3,
                                         width: Self.blockWidth, height: CGFloat(range.count) * lh - 6)
            }
            if changed {
                let rebuilt = DisplayDoc(doc: doc, phantoms: secondary ? [:] : ws.phantomLines(for: doc), blocks: blocks(for: blockSpecs), folds: foldRanges)
                self.display = rebuilt
                load(rebuilt, into: tv, keepScroll: true)
                applyBackgrounds(selection: secondary ? nil : ws.selection, highlights: secondary ? [] : ws.highlightRanges)
                DispatchQueue.main.async { [weak self] in self?.layoutBlocks() }
            }
        }

        var ws: Workspace
        weak var textView: SourceTextView?
        weak var gutter: GutterView?
        weak var minimap: MinimapView?
        let hover = HoverController()
        var vim: VimController?
        /// The caret's display line and column, kept so a re-render can put it back.
        var caretAt: (line: DisplayDoc.Entry, col: Int)?
        /// Follows the minimap preferences while the editor is open.
        var minimapWidth: NSLayoutConstraint?
        var hunkRegions: [HunkRegion] = []
        var hunkRegionsKey = ""
        var minimapWidths: [LineShape] = []
        var documentID: UUID?
        var document: SourceDocument?
        var display: DisplayDoc?
        var styleVersion = -1
        var revealToken = -1
        var diffMarkers: [Int: DiffLineKind] = [:]
        var inlineDiffs: (real: [Int: [NSRange]], phantom: [Int: [NSRange]]) = ([:], [:])
        var changeBars: [Int: ChangeBar] = [:]
        /// First lines of foldable functions, true where folded; the gutter draws their chevrons.
        var foldHeaders: [Int: Bool] = [:]
        var diagnostics: [Diagnostic] = []
        var traceLines: Set<Int> = []
        var bookmarkedLines: Set<Int> = []
        /// Line -> step number for steps of the active code path in this file.
        var stepBadges: [Int: Int] = [:]
        /// Line -> step number a call site on that line leads to.
        var stepPills: [Int: Int] = [:]
        var currentStepLine: Int?
        /// Zero-based line -> true when an unresolved thread or pending comment sits there.
        var commentLines: [Int: Bool] = [:]
        private var lastBackgroundKey = ""

        let secondary: Bool
        private var syncing = false
        private var layoutTimer: Timer?

        /// Files up to this many display lines lay out contiguously on open so `tv.frame.height`
        /// is exact immediately and scrolling to the bottom never hits an estimated clamp.
        static let eagerLayoutLineLimit = 6_000
        /// Characters laid out per run-loop tick on larger files (scheduled in `.common` mode so
        /// layout finishes even while the user is actively trackpad-scrolling).
        static let layoutChunkChars = 150_000

        init(ws: Workspace, secondary: Bool) {
            self.ws = ws
            self.secondary = secondary
        }

        func stopProgressiveLayout() {
            layoutTimer?.invalidate()
            layoutTimer = nil
        }

        private func startProgressiveLayout(in tv: NSTextView) {
            stopProgressiveLayout()
            let timer = Timer(timeInterval: 0.016, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.stepProgressiveLayout() }
            }
            RunLoop.main.add(timer, forMode: .common)
            layoutTimer = timer
        }

        private func stepProgressiveLayout() {
            guard let tv = textView, let lm = tv.layoutManager, let storage = tv.textStorage else {
                stopProgressiveLayout()
                return
            }
            let len = storage.length
            let start = lm.firstUnlaidCharacterIndex()
            if start >= len {
                lm.allowsNonContiguousLayout = false
                tv.sizeToFit()
                if let clip = tv.enclosingScrollView?.contentView { tv.enclosingScrollView?.reflectScrolledClipView(clip) }
                gutter?.needsDisplay = true
                minimap?.needsDisplay = true
                stopProgressiveLayout()
                return
            }
            let end = min(len, start + Self.layoutChunkChars)
            lm.ensureLayout(forCharacterRange: NSRange(location: start, length: end - start))
            tv.sizeToFit()
            if let clip = tv.enclosingScrollView?.contentView { tv.enclosingScrollView?.reflectScrolledClipView(clip) }
            minimap?.needsDisplay = true
        }

        /// Ensures layout is complete up to `charIndex` (or the full document when `charIndex` is
        /// nil or near the end), updating `tv.frame.height` so scrolling never clamps early.
        func finishLayoutIfNeeded(upTo charIndex: Int? = nil) {
            guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer, let storage = tv.textStorage else { return }
            let len = storage.length
            let unlaid = lm.firstUnlaidCharacterIndex()
            guard unlaid < len else {
                stopProgressiveLayout()
                return
            }
            if let target = charIndex, target < Int(Double(len) * 0.7) {
                guard target >= unlaid else { return }
                let end = min(len, target + Self.layoutChunkChars / 2)
                lm.ensureLayout(forCharacterRange: NSRange(location: unlaid, length: end - unlaid))
                tv.sizeToFit()
            } else {
                lm.allowsNonContiguousLayout = false
                lm.ensureLayout(for: tc)
                tv.sizeToFit()
                stopProgressiveLayout()
            }
            if let clip = tv.enclosingScrollView?.contentView { tv.enclosingScrollView?.reflectScrolledClipView(clip) }
            gutter?.needsDisplay = true
            minimap?.needsDisplay = true
        }

        private func ensureLayoutIfNearBottom() {
            guard let tv = textView, let lm = tv.layoutManager, let storage = tv.textStorage,
                  lm.firstUnlaidCharacterIndex() < storage.length else { return }
            let vis = tv.visibleRect
            let margin = max(vis.height * 2, 1200)
            if vis.maxY >= tv.frame.height - margin {
                finishLayoutIfNeeded()
            }
        }

        /// Set while the code moves the caret, so that does not count as the user moving it.
        var movingCaret = false

        /// The caret moved by keyboard or click: it becomes the workspace cursor.
        func textViewDidChangeSelection(_ notification: Notification) {
            guard !secondary, !movingCaret, let tv = textView, let display else { return }
            let r = tv.selectedRange()
            guard r.location <= display.ns.length else { return }
            let dpos = display.lines.position(of: r.location)
            gutter?.needsDisplay = true
            caretAt = display.entry(dpos.line).map { ($0, dpos.col) }
            guard let pos = display.realPos(dpos) else {
                switch display.entry(dpos.line) {
                case .phantom(let p): ws.removedLineAtCaret = p.otherLine + 1
                case .fold(let f):
                    // On a placeholder the caret stands for the folded lines, so fold commands apply to them.
                    if ws.removedLineAtCaret != nil { ws.removedLineAtCaret = nil }
                    let first = SourcePos(line: f.lowerBound, col: 0)
                    if ws.cursor != first { ws.cursor = first }
                default: break
                }
                return
            }
            if ws.removedLineAtCaret != nil { ws.removedLineAtCaret = nil }
            if ws.cursor != pos { ws.cursor = pos }
            // The current-line highlight follows the caret; a navigation target's highlight ends here.
            let here = SourceRange(start: pos, end: pos)
            if r.length == 0, ws.selection != here { ws.selection = here }
        }

        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool { false }

        /// Puts the caret at a range's start without reporting it back as a user move.
        func placeCaret(_ range: SourceRange) {
            guard let tv = textView, let display else { return }
            let off = display.displayOffset(range.start)
            guard off <= (tv.textStorage?.length ?? 0) else { return }
            movingCaret = true
            tv.setSelectedRange(NSRange(location: off, length: 0))
            movingCaret = false
        }

        /// Split view: the main pane reports its top line; the old-side pane scrolls to match.
        /// Both panes finish layout ahead of scrolling if a huge file is still laying out.
        func observeScrolling(_ clip: NSClipView) {
            if secondary {
                ws.splitScroller = { [weak self] oldLine in self?.scrollTop(toRealLine: oldLine) }
            }
            NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.ensureLayoutIfNearBottom()
                    if !self.secondary { self.reportTopLine() }
                }
            }
        }

        private func reportTopLine() {
            guard !syncing, ws.diffMode == .split, let scroller = ws.splitScroller, let tv = textView, let lm = tv.layoutManager,
                  let tc = tv.textContainer, let display, let doc = document else { return }
            let visible = tv.visibleRect
            let g = lm.glyphIndex(for: NSPoint(x: 0, y: visible.minY + 4), in: tc)
            let idx = lm.characterIndexForGlyph(at: g)
            let dline = display.lines.position(of: min(idx, display.ns.length)).line
            let real: Int
            switch display.entry(dline) {
            case .real(let l): real = l
            default: real = (display.realPos(SourcePos(line: dline + 1, col: 0))?.line) ?? 0
            }
            scroller(ws.oldLine(forNew: real, path: doc.path))
        }

        func scrollTop(toRealLine line: Int) {
            guard let tv = textView, let lm = tv.layoutManager, let display, let clip = tv.enclosingScrollView?.contentView,
                  display.ns.length > 0 else { return }
            let off = display.lines.offset(of: SourcePos(line: display.displayLine(line), col: 0))
            let g = lm.glyphIndexForCharacter(at: min(off, display.ns.length - 1))
            let rect = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
            syncing = true
            clip.setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: max(0, rect.minY + tv.textContainerInset.height - 4)))
            tv.enclosingScrollView?.reflectScrolledClipView(clip)
            syncing = false
            gutter?.needsDisplay = true
        }

        /// Shows `display`. With `keepScroll`, the line at the top and the caret stay where they were,
        /// moved through `shift` when the text changed.
        func load(_ display: DisplayDoc, into tv: NSTextView, keepScroll: Bool, shift: LineShift? = nil) {
            // Replacing the text moves the selection; that is not the user moving the caret.
            movingCaret = true
            defer { movingCaret = false }
            let doc = display.doc
            let font = Theme.codeFont
            let italic = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            let para = NSMutableParagraphStyle()
            para.lineHeightMultiple = Prefs.lineSpacing
            para.tabStops = []
            para.defaultTabInterval = font.advancement(forGlyph: font.glyph(withName: "space")).width * CGFloat(Prefs.tabWidth)
            let attr = NSMutableAttributedString(string: display.text, attributes: [
                .font: font, .foregroundColor: Theme.text, .paragraphStyle: para,
            ])
            attr.beginEditing()
            let len = attr.length
            func paint(_ range: NSRange, _ kind: TokenKind) {
                guard range.length > 0, NSMaxRange(range) <= len else { return }
                attr.addAttribute(.foregroundColor, value: Theme.color(kind), range: range)
                if kind == .docComment || kind == .comment { attr.addAttribute(.font, value: italic, range: range) }
            }
            let folded = !display.hiddenLines.isEmpty
            for t in doc.syntax.tokens {
                if folded, display.isFolded(doc.lines.position(of: t.range.location).line) { continue }
                let a = display.displayOffset(realOffset: t.range.location)
                let b = display.displayOffset(realOffset: NSMaxRange(t.range))
                paint(NSRange(location: a, length: b - a), t.kind)
            }
            for (i, e) in display.entries.enumerated() {
                switch e {
                case .phantom(let p):
                    let start = display.lines.starts[i]
                    for t in p.tokens { paint(NSRange(location: start + t.range.location, length: t.range.length), t.kind) }
                case .fold:
                    let r = display.lines.lineRange(i)
                    if NSMaxRange(r) <= len {
                        attr.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: r)
                        attr.addAttribute(.font, value: italic, range: r)
                        attr.addAttribute(.toolTip, value: "Folded; click, or use Unfold Function, to show", range: r)
                    }
                default: break
                }
            }
            attr.endEditing()
            let origin = tv.enclosingScrollView?.contentView.bounds.origin
            var anchor = keepScroll ? shown.flatMap { topAnchor($0, tv) } : nil
            if let shift, let a = anchor { anchor = (shift.map(a.line), a.offset) }
            // The caret's line as shown now, whether the user or a jump put it there.
            var at = caretAt
            if keepScroll, let old = shown, tv.selectedRange().location <= old.ns.length {
                let dpos = old.lines.position(of: tv.selectedRange().location)
                if let e = old.entry(dpos.line) { at = (e, dpos.col) }
            }
            var movedCaret: SourcePos?
            if let shift, let a = at {
                switch a.line {
                case .real(let l):
                    at = (.real(shift.map(l)), a.col)
                    if shift.map(l) != l { movedCaret = SourcePos(line: shift.map(l), col: a.col) }
                case .fold(let f): at = (.fold(shift.map(f.lowerBound)...max(shift.map(f.lowerBound), shift.map(f.upperBound))), a.col)
                default: break
                }
            }
            stopProgressiveLayout()
            let eager = display.lines.lineCount <= Self.eagerLayoutLineLimit
            tv.layoutManager?.allowsNonContiguousLayout = !eager
            if let storage = tv.textStorage {
                // Emptying first keeps the copy linear: inserting style runs ahead of the old text's
                // runs shifts all of those on every insert.
                storage.beginEditing()
                storage.deleteCharacters(in: NSRange(location: 0, length: storage.length))
                storage.setAttributedString(attr)
                storage.endEditing()
            }
            shown = display
            minimapWidths = Self.shapes(display)
            if eager, let lm = tv.layoutManager, let tc = tv.textContainer {
                lm.ensureLayout(for: tc)
            }
            tv.sizeToFit()
            if !eager { startProgressiveLayout(in: tv) }
            // A re-render of the same file keeps the caret on the same line, real or phantom.
            var caret = 0
            if keepScroll, !secondary, let at {
                let line: Int? = switch at.line {
                case .real(let l): display.displayLine(l)
                case .phantom(let p): display.entries.firstIndex { if case .phantom(let q) = $0 { q == p } else { false } }
                case .block: nil
                case .fold(let f): display.displayLine(f.lowerBound)
                }
                if let line { caret = min(display.lines.lineRange(line).location + at.col, NSMaxRange(display.lines.lineRange(line))) }
            }
            tv.setSelectedRange(NSRange(location: min(caret, display.ns.length), length: 0))
            caretAt = keepScroll && !secondary ? at : nil
            if let p = movedCaret, !secondary {
                DispatchQueue.main.async { [ws] in
                    ws.cursor = p
                    ws.selection = SourceRange(start: p, end: p)
                }
            }
            lastBackgroundKey = ""
            gutter?.invalidateLineCache()
            if let r = revealed, r.path == display.doc.path, Date().timeIntervalSince(r.at) < 1.5 {
                // Text arriving right after a jump (inline diff, embedded views, folds) keeps the jump's target in view.
                scrollTo(r.range)
            } else if keepScroll, let origin, let clip = tv.enclosingScrollView?.contentView {
                // Keep the same source line at the top, so lines added or removed above do not move the view.
                var y = origin.y
                if let anchor, let lm = tv.layoutManager, display.ns.length > 0 {
                    let off = display.lines.starts[min(display.displayLine(anchor.line), display.lines.lineCount - 1)]
                    let rect = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: min(off, display.ns.length - 1)), effectiveRange: nil)
                    y = max(0, rect.minY + anchor.offset + tv.textContainerInset.height)
                }
                clip.setBoundsOrigin(NSPoint(x: origin.x, y: y))
                tv.enclosingScrollView?.reflectScrolledClipView(clip)
            } else if let clip = tv.enclosingScrollView?.contentView {
                // The top-left of the content sits at minus the left inset; plain `scroll(.zero)` would
                // cut off the start of every line by the inset's width.
                let left = tv.enclosingScrollView?.contentInsets.left ?? 0
                clip.setBoundsOrigin(NSPoint(x: -left, y: 0))
                tv.enclosingScrollView?.reflectScrolledClipView(clip)
            }
        }

        func applyBackgrounds(selection: SourceRange?, highlights: [SourceRange]) {
            guard let tv = textView, let lm = tv.layoutManager, let doc = document, let display else { return }
            let key = "\(documentID?.uuidString ?? "")|\(display.fingerprint)|\(styleVersion)|\(String(describing: selection))|\(highlights.count)|\(highlights.first.map { "\($0)" } ?? "")|\(diffMarkers.count)|\(inlineDiffs.real.count)|\(inlineDiffs.phantom.count)|\(traceLines.sorted())"
            if key == lastBackgroundKey { return }
            lastBackgroundKey = key
            let full = NSRange(location: 0, length: tv.textStorage?.length ?? 0)
            lm.removeTemporaryAttribute(.backgroundColor, forCharacterRange: full)
            func displayLineRange(_ dl: Int) -> NSRange {
                let r = display.lines.lineRange(dl)
                return NSRange(location: r.location, length: min(r.length + 1, full.length - r.location))
            }
            func lineRange(_ real: Int) -> NSRange { displayLineRange(display.displayLine(real)) }
            for r in doc.syntax.testLineRanges {
                let a = lineRange(r.lowerBound).location
                let b = NSMaxRange(display.lines.lineRange(display.displayLine(r.upperBound)))
                lm.addTemporaryAttribute(.backgroundColor, value: Theme.testRegion, forCharacterRange: NSRange(location: a, length: max(0, b - a)))
            }
            for (line, kind) in diffMarkers where line < doc.lines.lineCount {
                lm.addTemporaryAttribute(.backgroundColor, value: kind == .added ? Theme.added : Theme.removed, forCharacterRange: lineRange(line))
                if let spans = inlineDiffs.real[line], !display.isFolded(line) {
                    let dl = display.displayLine(line)
                    let base = display.lines.lineRange(dl)
                    let emphasis = kind == .added ? Theme.addedEmphasis : Theme.removedEmphasis
                    for span in spans {
                        let r = NSRange(location: base.location + span.location, length: span.length)
                        if NSMaxRange(r) <= NSMaxRange(base) && NSMaxRange(r) <= full.length {
                            lm.addTemporaryAttribute(.backgroundColor, value: emphasis, forCharacterRange: r)
                        }
                    }
                }
            }
            for (i, e) in display.entries.enumerated() {
                guard case .phantom(let p) = e else { continue }
                lm.addTemporaryAttribute(.backgroundColor, value: p.kind == .added ? Theme.added : Theme.removed, forCharacterRange: displayLineRange(i))
                if let spans = inlineDiffs.phantom[p.otherLine] {
                    let base = display.lines.lineRange(i)
                    let emphasis = p.kind == .added ? Theme.addedEmphasis : Theme.removedEmphasis
                    for span in spans {
                        let r = NSRange(location: base.location + span.location, length: span.length)
                        if NSMaxRange(r) <= NSMaxRange(base) && NSMaxRange(r) <= full.length {
                            lm.addTemporaryAttribute(.backgroundColor, value: emphasis, forCharacterRange: r)
                        }
                    }
                }
            }
            for line in traceLines where line < doc.lines.lineCount && diffMarkers[line] == nil {
                lm.addTemporaryAttribute(.backgroundColor, value: Theme.traceLine, forCharacterRange: lineRange(line))
            }
            for h in highlights {
                let r = display.displayRange(h)
                if NSMaxRange(r) <= full.length { lm.addTemporaryAttribute(.backgroundColor, value: Theme.occurrence, forCharacterRange: r) }
            }
            if let sel = selection {
                lm.addTemporaryAttribute(.backgroundColor, value: Theme.currentLine, forCharacterRange: lineRange(sel.start.line))
                let r = display.displayRange(sel)
                if r.length > 0, NSMaxRange(r) <= full.length { lm.addTemporaryAttribute(.backgroundColor, value: Theme.target, forCharacterRange: r) }
            }
        }

        /// The last location scrolled to, in which file, and when; a re-render of that file soon after
        /// scrolls there again.
        var revealed: (range: SourceRange, path: String, at: Date)?

        func reveal(_ range: SourceRange) {
            revealed = (range, document?.path ?? "", Date())
            // Defer one turn so a freshly loaded document has a laid-out frame to scroll within. The
            // target is mapped into the text shown when the scroll happens, not when it was asked for.
            DispatchQueue.main.async { [weak self] in self?.scrollTo(range) }
        }

        private func scrollTo(_ range: SourceRange) {
            guard let tv = textView, let lm = tv.layoutManager, let display,
                  let clip = tv.enclosingScrollView?.contentView else { return }
            let len = tv.textStorage?.length ?? 0
            let start = min(display.displayOffset(range.start), max(0, len - 1))
            guard len > 0 else { return }
            finishLayoutIfNeeded(upTo: start)
            let g = lm.glyphIndexForCharacter(at: start)
            var rect = lm.lineFragmentUsedRect(forGlyphAt: g, effectiveRange: nil)
            rect.origin.y += tv.textContainerInset.height
            let caretX = lm.location(forGlyphAt: g).x + rect.minX
            let visible = clip.bounds
            // Every line is the same height, so the full height needs no layout of the whole text,
            // and holds before the frame has grown to new text.
            let contentHeight = max(tv.frame.height, CGFloat(display.lines.lineCount + 1) * lineHeight + tv.textContainerInset.height * 2)
            let maxY = max(0, contentHeight - visible.height)
            let y = min(maxY, max(0, rect.midY - visible.height * 0.35))
            // Scroll sideways only when the target's start would be off screen.
            let x = caretX > visible.width - 120 ? max(0, caretX - 80) : 0
            let left = tv.enclosingScrollView?.contentInsets.left ?? 0
            clip.setBoundsOrigin(NSPoint(x: x - left, y: y))
            tv.enclosingScrollView?.reflectScrolledClipView(clip)
            gutter?.needsDisplay = true
            minimap?.needsDisplay = true
        }

        /// The real line at the top of the view and how far into it the view starts.
        private func topAnchor(_ d: DisplayDoc, _ tv: NSTextView) -> (line: Int, offset: CGFloat)? {
            guard let lm = tv.layoutManager, let tc = tv.textContainer, d.ns.length > 0 else { return nil }
            let top = tv.visibleRect.minY - tv.textContainerInset.height
            let g = lm.glyphIndex(for: NSPoint(x: 0, y: max(0, top)), in: tc)
            var dl = d.lines.position(of: lm.characterIndexForGlyph(at: g)).line
            // Phantom, folded and embedded lines have no line of their own in the new text; use the next real one.
            while dl < d.entries.count {
                if case .real(let l) = d.entries[dl] {
                    let off = d.lines.starts[dl]
                    let rect = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: min(off, d.ns.length - 1)), effectiveRange: nil)
                    return (l, top - rect.minY)
                }
                dl += 1
            }
            return nil
        }

        /// Real document position under a point; nil over a phantom (other-side) line.
        func position(at point: NSPoint) -> SourcePos? {
            guard let tv = textView, let display else { return nil }
            let idx = tv.characterIndexForInsertion(at: point)
            guard idx <= display.ns.length else { return nil }
            return display.realPos(display.lines.position(of: idx))
        }

        func click(at p: SourcePos, command: Bool, option: Bool = false) {
            guard !secondary else { return }
            if option { ws.peekDefinition(at: p) } else if command { ws.goToDefinition(at: p) } else { ws.didClick(at: p) }
        }

        func menu(at p: SourcePos) -> NSMenu {
            guard !secondary else { return NSMenu() }
            ws.didClick(at: p)
            let m = NSMenu()
            let word = document?.word(at: p)?.0
            func item(_ title: String, _ action: @escaping () -> Void) {
                let i = ClosureMenuItem(title: title, action: action)
                m.addItem(i)
            }
            if let word {
                item("Go to Definition of \(word)") { [ws] in ws.goToDefinition(at: p) }
                item("Peek Definition of \(word)") { [ws] in ws.peekDefinition(at: p) }
                item("Show Callers") { [ws] in
                    if let c = ws.context { c.callDirection = .incoming; Task { await ws.loadCalls(c) } }
                }
                item("Show Callees") { [ws] in
                    if let c = ws.context { c.callDirection = .outgoing; Task { await ws.loadCalls(c) } }
                }
                m.addItem(.separator())
            }
            item("Add to Code Path") { [ws] in ws.addCurrentToTrace() }
            item("New Code Path from Here") { [ws] in ws.newCodePath(fromCursor: true) }
            item("Toggle Mark") { [ws] in ws.toggleMark() }
            if let doc = document, ws.reviewFile(for: doc) != nil {
                item(ws.review?.pullRequest != nil ? "Add Review Comment…" : "Add Review Note…") { [ws] in ws.draftComment() }
            }
            item("Open in External Editor") { [ws] in ws.openInExternalEditor() }
            m.addItem(.separator())
            item("Ask Claude About This…") { [ws] in ws.openAsk() }
            if let word {
                item("Generate Code Path for “\(word)” with Claude") { [ws] in
                    ws.generateTrace("How does `\(word)` get invoked, and what does it do end to end?", includeAnchor: true)
                }
            }
            return m
        }
    }
}

/// Fills each text background over the full height of its line fragment, on whole device pixels.
/// AppKit hands over rects rounded to half points, so where a line's background is split into
/// several runs a rect can reach a pixel row into the next line, and the translucent colors of the
/// two lines overlap there as a bright seam.
final class CodeLayoutManager: NSLayoutManager {
    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int,
                                          forCharacterRange charRange: NSRange, color: NSColor) {
        guard let cg = NSGraphicsContext.current?.cgContext, let origin = firstTextView?.textContainerOrigin else {
            return super.fillBackgroundRectArray(rectArray, count: rectCount, forCharacterRange: charRange, color: color)
        }
        var lines: [NSRect] = []
        enumerateLineFragments(forGlyphRange: glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)) { r, _, _, _, _ in
            lines.append(r.offsetBy(dx: origin.x, dy: origin.y))
        }
        var fills: [NSRect] = []
        for i in 0..<rectCount {
            let r = rectArray[i]
            let covered = lines.filter { min($0.maxY, r.maxY) - max($0.minY, r.minY) > $0.height / 2 }
            for l in covered.isEmpty ? [r] : covered {
                let d = cg.convertToDeviceSpace(NSRect(x: r.minX, y: l.minY, width: r.width, height: l.height))
                let x0 = d.minX.rounded(), x1 = d.maxX.rounded(), y0 = d.minY.rounded(), y1 = d.maxY.rounded()
                fills.append(cg.convertToUserSpace(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)))
            }
        }
        fills.withUnsafeBufferPointer {
            super.fillBackgroundRectArray($0.baseAddress!, count: fills.count, forCharacterRange: charRange, color: color)
        }
    }
}

final class ClosureMenuItem: NSMenuItem {
    private let closure: () -> Void
    init(title: String, action: @escaping () -> Void) {
        closure = action
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { closure() }
}

final class SourceTextView: NSTextView {
    weak var coordinator: CodeView.Coordinator?

    /// "→ step N" pills after call sites that lead to another step of the active code path.
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawHunkBoundary(dirtyRect)
        let (pills, display) = (coordinator?.stepPills ?? [:], coordinator?.display)
        guard !pills.isEmpty, let display, let lm = layoutManager, display.ns.length > 0 else { return }
        let font = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
        for (line, step) in pills {
            let dl = display.displayLine(line)
            let r = display.lines.lineRange(dl)
            let glyphs = lm.glyphRange(forCharacterRange: NSRange(location: r.location, length: max(1, r.length)), actualCharacterRange: nil)
            guard glyphs.location < lm.numberOfGlyphs else { continue }
            var used = lm.lineFragmentUsedRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            used.origin.y += textContainerInset.height
            used.origin.x += textContainerInset.width
            if r.length > 0, let tc = textContainer {
                let end = lm.boundingRect(forGlyphRange: NSRange(location: max(glyphs.location, NSMaxRange(glyphs) - 1), length: 1), in: tc)
                used.size.width = end.maxX
            }
            guard used.intersects(dirtyRect.insetBy(dx: -400, dy: -20)) else { continue }
            let label = NSAttributedString(string: "→ step \(step)", attributes: [.font: font, .foregroundColor: Theme.violet])
            let sz = label.size()
            let box = NSRect(x: used.maxX + 12, y: used.midY - sz.height / 2 - 2, width: sz.width + 10, height: sz.height + 4)
            Theme.violet.withAlphaComponent(0.16).setFill()
            NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
            label.draw(at: NSPoint(x: box.minX + 5, y: box.minY + 2))
        }
    }

    /// The selected review hunk: a tier-colored bar down its left edge and hairlines above and below.
    private func drawHunkBoundary(_ dirtyRect: NSRect) {
        guard Prefs.hunkBoundary else { return }
        let (region, display) = (coordinator?.hunkRegions.first(where: \.selected), coordinator?.display)
        guard let region, let display, let lm = layoutManager, display.ns.length > 0 else { return }
        func fragment(_ dl: Int) -> NSRect {
            let off = display.lines.starts[min(dl, display.lines.lineCount - 1)]
            let g = lm.glyphIndexForCharacter(at: min(off, display.ns.length - 1))
            var r = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil, withoutAdditionalLayout: true)
            r.origin.y += textContainerInset.height
            return r
        }
        let top = fragment(region.lines.lowerBound).minY, bottom = fragment(region.lines.upperBound).maxY
        let box = NSRect(x: 0, y: top, width: bounds.width, height: bottom - top)
        guard box.insetBy(dx: 0, dy: -30).intersects(dirtyRect) else { return }
        let vis = visibleRect
        region.color.withAlphaComponent(0.9).setFill()
        NSRect(x: vis.minX + 1, y: top, width: 3, height: bottom - top).fill()
        region.color.withAlphaComponent(0.55).setStroke()
        for yy in [top + 0.5, bottom - 0.5] {
            let p = NSBezierPath()
            p.move(to: NSPoint(x: vis.minX, y: yy))
            p.line(to: NSPoint(x: vis.maxX, y: yy))
            p.lineWidth = 1
            p.setLineDash([4, 3], count: 2, phase: 0)
            p.stroke()
        }
    }

    /// A 2 pt caret, easier to find in a read-mostly view than the default hairline; a block over
    /// the character in vim normal mode.
    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        var r = rect
        if VimController.enabled, coordinator?.vim?.isNormal == true {
            let font = Theme.codeFont
            r.size.width = font.advancement(forGlyph: font.glyph(withName: "M")).width
            if flag {
                color.withAlphaComponent(0.45).setFill()
                r.fill(using: .sourceOver)
            } else {
                setNeedsDisplay(r, avoidAdditionalLayout: true)
            }
            return
        }
        r.size.width = 2
        super.drawInsertionPoint(in: r, color: color, turnedOn: flag)
    }

    override func keyDown(with event: NSEvent) {
        coordinator?.hover.hide()
        if let vim = coordinator?.vim, vim.handle(event) { return }
        // With vim navigation on, letters that are not commands do nothing rather than beep.
        if VimController.enabled, event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
           let c = event.characters?.first, !c.isNewline, event.keyCode != 53, event.keyCode < 115 { return }
        super.keyDown(with: event)
    }

    /// Escape in a text view asks for completions; this view has none.
    override func complete(_ sender: Any?) {}

    override func setNeedsDisplay(_ invalidRect: NSRect, avoidAdditionalLayout flag: Bool) {
        // The wider caret needs its extra columns redrawn when it blinks off.
        var r = invalidRect
        r.size.width += VimController.enabled ? Theme.codeFont.pointSize : 1
        super.setNeedsDisplay(r, avoidAdditionalLayout: flag)
    }

    private var hoverArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = hoverArea { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(a)
        hoverArea = a
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let p = convert(event.locationInWindow, from: nil)
        MainActor.assumeIsolated { coordinator?.hover.mouseMoved(at: p) }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        MainActor.assumeIsolated { coordinator?.hover.pointerLeft() }
    }

    override func scrollWheel(with event: NSEvent) {
        MainActor.assumeIsolated {
            coordinator?.hover.hide()
            coordinator?.revealed = nil
        }
        super.scrollWheel(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        MainActor.assumeIsolated { coordinator?.hover.hide() }
        super.mouseDown(with: event)
        guard event.clickCount == 1, selectedRange().length == 0 else { return }
        let p = convert(event.locationInWindow, from: nil)
        let cmd = event.modifierFlags.contains(.command)
        let opt = event.modifierFlags.contains(.option)
        MainActor.assumeIsolated {
            guard let c = coordinator else { return }
            if let pos = c.position(at: p) {
                c.click(at: pos, command: cmd, option: opt)
            } else if let display = c.display, !c.secondary,
                      case .fold(let f) = display.entry(display.lines.position(of: characterIndexForInsertion(at: p)).line) {
                c.ws.unfold(containing: f.lowerBound, in: display.doc)
            }
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = convert(event.locationInWindow, from: nil)
        guard let pos = coordinator?.position(at: p) else { return super.menu(for: event) }
        return coordinator?.menu(at: pos)
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        if event.modifierFlags.contains(.command) { NSCursor.pointingHand.set() } else { NSCursor.iBeam.set() }
    }
}

/// Line numbers plus markers: diff (+/-), diagnostics, trace steps and marks. Overlays the left
/// edge of the scroll view, which reserves the space with a content inset.
final class GutterView: NSView {
    weak var textView: NSTextView?
    weak var coordinator: CodeView.Coordinator?
    let thickness: CGFloat = 84
    /// The fold chevrons' column, between the line numbers and the change bar.
    private var chevronColumn: ClosedRange<CGFloat> { (thickness - 16)...(thickness - 4) }
    /// The pointer is over the gutter: open functions show their chevrons too.
    private var hovering = false

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

    init(textView: NSTextView, coordinator: CodeView.Coordinator) {
        self.textView = textView
        self.coordinator = coordinator
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    @objc func redraw() { needsDisplay = true }

    func invalidateLineCache() { needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        Theme.gutter.setFill()
        bounds.fill()
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        let (diff, diags, trace, marks, display, selLine, comments) =
            (coordinator?.diffMarkers ?? [:], coordinator?.diagnostics ?? [], coordinator?.traceLines ?? [],
             coordinator?.bookmarkedLines ?? [], coordinator?.display, coordinator?.ws.cursor?.line, coordinator?.commentLines ?? [:])
        let (badges, currentStep) = (coordinator?.stepBadges ?? [:], coordinator?.currentStepLine)
        let bars = coordinator?.changeBars ?? [:]
        let foldHeaders = coordinator?.foldHeaders ?? [:]
        let chevronConfig = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold).applying(.init(paletteColors: [Theme.gutterText]))
        let caretLine = tv.selectedRange().location <= (display?.ns.length ?? 0) ? display.map { $0.lines.position(of: tv.selectedRange().location).line } : nil
        guard let display, display.ns.length > 0 else { return }
        let visible = tv.visibleRect
        let glyphRange = lm.glyphRange(forBoundingRect: visible, in: tc)
        let charRange = lm.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let font = NSFont.monospacedDigitSystemFont(ofSize: max(9, Theme.codeFont.pointSize - 2), weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.gutterText]
        let boldAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .bold), .foregroundColor: Theme.text]
        let diagLines = Dictionary(grouping: diags, by: { $0.location.line })
        var dline = display.lines.position(of: charRange.location).line
        let inset = tv.textContainerInset.height
        while dline < display.lines.lineCount {
            let start = display.lines.starts[dline]
            if start > NSMaxRange(charRange) { break }
            let g = lm.glyphIndexForCharacter(at: min(start, display.ns.length - 1))
            var lineRect = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil, withoutAdditionalLayout: true)
            if start >= display.ns.length { lineRect = lm.extraLineFragmentRect }
            let y = convert(NSPoint(x: 0, y: lineRect.minY + inset), from: tv).y
            let h = lineRect.height
            switch display.entry(dline) {
            case .phantom(let p):
                // Other-side line: its own line number, tinted, with a +/- sign.
                let color = p.kind == .added ? Theme.addedMarker : Theme.removedMarker
                color.setFill()
                NSRect(x: thickness - 3, y: y, width: 3, height: h).fill()
                let pf = dline == caretLine ? NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .bold) : font
                let str = NSAttributedString(string: "\(p.kind == .added ? "+" : "−")\(p.otherLine + 1)", attributes: [.font: pf, .foregroundColor: color])
                let size = str.size()
                str.draw(at: NSPoint(x: thickness - size.width - 18, y: y + (h - size.height) / 2))
            case .real(let line):
                if let k = diff[line] {
                    (k == .added ? Theme.addedMarker : Theme.removedMarker).setFill()
                    NSRect(x: thickness - 3, y: y, width: 3, height: h).fill()
                }
                switch bars[line] {
                case .added?, .modified?:
                    (bars[line] == .added ? Theme.addedMarker : Theme.modifiedMarker).setFill()
                    NSRect(x: thickness - 3, y: y, width: 3, height: h).fill()
                case .deletedAbove?:
                    Theme.removedMarker.setFill()
                    let tick = NSBezierPath()
                    tick.move(to: NSPoint(x: thickness - 6, y: y - 3))
                    tick.line(to: NSPoint(x: thickness, y: y))
                    tick.line(to: NSPoint(x: thickness - 6, y: y + 3))
                    tick.close()
                    tick.fill()
                case nil: break
                }
                if let open = comments[line] {
                    let img = NSImage(systemSymbolName: open ? "bubble.left.fill" : "bubble.left", accessibilityDescription: nil)
                    let tinted = img?.withSymbolConfiguration(.init(paletteColors: [open ? .systemOrange : .secondaryLabelColor]))
                    tinted?.draw(in: NSRect(x: 3, y: y + h / 2 - 5, width: 11, height: 10))
                }
                if let d = diagLines[line]?.first {
                    (d.level == .error ? Theme.negative : Theme.caution).setFill()
                    NSBezierPath(ovalIn: NSRect(x: 17, y: y + h / 2 - 3, width: 6, height: 6)).fill()
                }
                if let n = badges[line] {
                    let r = NSRect(x: 17, y: y + h / 2 - 7, width: 14, height: 14)
                    let path = NSBezierPath(ovalIn: r)
                    if line == currentStep { Theme.violet.setFill(); path.fill() }
                    else { Theme.violet.setStroke(); path.lineWidth = 1.2; path.stroke() }
                    let num = NSAttributedString(string: String(n), attributes: [.font: NSFont.systemFont(ofSize: 8.5, weight: .bold),
                                                                                 .foregroundColor: line == currentStep ? NSColor.white : Theme.violet])
                    let sz = num.size()
                    num.draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2))
                } else if trace.contains(line) {
                    Theme.violet.setFill()
                    NSBezierPath(roundedRect: NSRect(x: 25, y: y + h / 2 - 3, width: 6, height: 6), xRadius: 1, yRadius: 1).fill()
                }
                if marks.contains(line) {
                    NSColor.systemBlue.setFill()
                    NSRect(x: 33, y: y + 2, width: 3, height: h - 4).fill()
                }
                if let folded = foldHeaders[line], folded || hovering,
                   let img = NSImage(systemSymbolName: folded ? "chevron.right" : "chevron.down", accessibilityDescription: folded ? "Unfold" : "Fold")?
                    .withSymbolConfiguration(chevronConfig) {
                    let s = img.size
                    img.draw(in: NSRect(x: chevronColumn.lowerBound + (chevronColumn.upperBound - chevronColumn.lowerBound - s.width) / 2,
                                        y: y + (h - s.height) / 2, width: s.width, height: s.height))
                }
                let str = NSAttributedString(string: "\(line + 1)", attributes: (caretLine.map { $0 == dline } ?? (line == selLine)) ? boldAttrs : attrs)
                let size = str.size()
                str.draw(at: NSPoint(x: thickness - size.width - 18, y: y + (h - size.height) / 2))
            case .block, .fold, nil:
                break
            }
            dline += 1
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        let p = tv.convert(event.locationInWindow, from: nil)
        let idx = lm.characterIndex(for: NSPoint(x: 0, y: p.y - tv.textContainerInset.height), in: tc, fractionOfDistanceBetweenInsertionPoints: nil)
        let x = convert(event.locationInWindow, from: nil).x
        MainActor.assumeIsolated {
            guard let c = coordinator, let display = c.display,
                  let line = display.realPos(display.lines.position(of: idx))?.line else { return }
            if chevronColumn.contains(x), c.foldHeaders[line] != nil, let d = c.document {
                c.ws.toggleFold(id: line, in: d)
                return
            }
            c.ws.cursor = SourcePos(line: line, col: 0)
            if event.clickCount == 2 { c.ws.toggleMark() }
            needsDisplay = true
        }
    }
}
