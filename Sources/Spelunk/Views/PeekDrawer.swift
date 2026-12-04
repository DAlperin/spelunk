import AppKit
import SwiftUI

/// A drawer under the editor that shows a definition, caller or reference in place: the file around
/// the target line, read-only, with the editor above left where it was. ↑ and ↓ walk the results,
/// Return goes there for real and Esc closes.
struct PeekDrawer: View {
    @Bindable var ws: Workspace
    let state: PeekState
    @AppStorage(Prefs.Key.peekHeight) private var height = PeekDrawer.defaultHeight
    @State private var document: SourceDocument?
    @State private var missing = false
    @State private var dragStart: Double?

    static let defaultHeight = 240.0
    static let heightRange = 96.0...720.0

    var body: some View {
        let item = state.current
        VStack(spacing: 0) {
            resizeHandle
            header(item)
            Divider()
            Group {
                if let d = document, d.path == item.location.path {
                    PeekCodeView(ws: ws, document: d, item: item, steps: state.items.count > 1)
                } else if missing {
                    PaneHint("Could not open \(item.location.path)").frame(maxHeight: .infinity, alignment: .top)
                } else {
                    Color(nsColor: Theme.background)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minHeight: Self.heightRange.lowerBound, idealHeight: height, maxHeight: height)
        .task(id: item.id) {
            missing = false
            let d = await ws.peekDocument(for: item.location)
            guard !Task.isCancelled else { return }
            document = d
            missing = d == nil
        }
    }

    /// The drawer's top edge: drag it to resize; the height is remembered.
    private var resizeHandle: some View {
        Rectangle().fill(Color.accentColor.opacity(0.75)).frame(height: 2)
            .overlay {
                Color.clear.frame(height: 10).contentShape(Rectangle())
                    .onHover { inside in
                        if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
                    }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { g in
                            let start = dragStart ?? height
                            dragStart = start
                            height = min(max(start - g.translation.height, Self.heightRange.lowerBound), Self.heightRange.upperBound)
                        }
                        .onEnded { _ in dragStart = nil })
            }
            .help("Drag to resize the peek drawer")
    }

    private func header(_ item: PeekItem) -> some View {
        HStack(spacing: 8) {
            Text("Peek").font(.callout.weight(.semibold))
            Text(item.title).font(.codeName).lineLimit(1).truncationMode(.middle).layoutPriority(1)
            Text(verbatim: "\(item.location.path):\(item.location.displayLine)").font(.code).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.head)
                .help(item.location.path)
            if let d = document, let label = d.revisionLabel, d.path == item.location.path {
                Tag(label, tint: d.side == .old ? Tint.negative : Tint.positive)
            }
            Text(verbatim: state.position).font(.caption).foregroundStyle(.secondary).lineLimit(1).layoutPriority(-1)
            WeakSourceTag(source: item.source)
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                if state.items.count > 1 {
                    Button { ws.stepPeek(-1) } label: { KeyCap("↑") }.help("Previous result (↑ with the drawer focused)")
                    Button { ws.stepPeek(1) } label: { KeyCap("↓") }.help("Next result (↓ with the drawer focused)")
                }
                Button { ws.openPeeked() } label: {
                    HStack(spacing: 4) { Text("Open"); KeyCap("↩") }
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
                }
                .help("Go to this place in the editor (Return with the drawer focused)")
                Button { ws.closePeek() } label: {
                    HStack(spacing: 4) { Image(systemName: "xmark"); KeyCap("Esc") }
                }
                .help("Close the peek drawer (Esc)")
            }
            .fixedSize()
        }
        .buttonStyle(.plain)
        .font(.callout)
        .padding(.horizontal, 10)
        .frame(height: 28)
    }
}

/// The drawer's text: a whole file with the editor's font and syntax colors, scrolled to the peeked line.
struct PeekCodeView: NSViewRepresentable {
    let ws: Workspace
    let document: SourceDocument
    let item: PeekItem
    /// Whether ↑ and ↓ walk a list of results rather than move the caret.
    let steps: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 400, height: proposal.height ?? 200)
    }

    func makeNSView(context: Context) -> NSView {
        let storage = NSTextStorage()
        let layout = CodeLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        container.widthTracksTextView = false
        layout.addTextContainer(container)
        let tv = PeekTextView(frame: .zero, textContainer: container)
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = false
        tv.allowsUndo = false
        tv.writingToolsBehavior = .none
        tv.drawsBackground = true
        tv.backgroundColor = Theme.background
        tv.textContainerInset = NSSize(width: 8, height: 6)
        tv.isHorizontallyResizable = true
        tv.isVerticallyResizable = true
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        tv.autoresizingMask = [.width]
        tv.selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor]

        let scroll = NSScrollView()
        scroll.documentView = tv
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.background
        scroll.automaticallyAdjustsContentInsets = false
        let gutter = PeekGutterView(textView: tv)
        scroll.contentInsets = NSEdgeInsets(top: 0, left: PeekGutterView.width, bottom: 0, right: 0)
        let host = NSView()
        host.clipsToBounds = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        gutter.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(scroll)
        host.addSubview(gutter)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: host.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            gutter.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            gutter.topAnchor.constraint(equalTo: host.topAnchor),
            gutter.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            gutter.widthAnchor.constraint(equalToConstant: PeekGutterView.width),
        ])
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(gutter, selector: #selector(PeekGutterView.redraw), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        context.coordinator.textView = tv
        context.coordinator.gutter = gutter
        return host
    }

    func updateNSView(_ host: NSView, context: Context) {
        let c = context.coordinator
        guard let tv = c.textView else { return }
        tv.ws = ws
        tv.steps = steps
        if c.documentID != document.id || c.styleVersion != ws.styleVersion {
            c.documentID = document.id
            c.styleVersion = ws.styleVersion
            tv.lines = document.lines
            tv.textStorage?.setAttributedString(PeekCodeView.highlighted(document))
            c.shownItem = nil
        }
        if c.shownItem != item.id {
            c.shownItem = item.id
            let last = max(0, document.lines.lineCount - 1)
            let first = min(item.location.range.start.line, last)
            tv.targetLines = first...min(max(item.location.range.end.line, first), last)
            let start = document.lines.offset(of: item.location.range.start)
            tv.setSelectedRange(NSRange(location: min(start, document.ns.length), length: 0))
            tv.needsDisplay = true
            c.gutter?.targetLines = tv.targetLines
            c.gutter?.needsDisplay = true
            // The first pass can run before the drawer has its size; the scroll waits for layout.
            DispatchQueue.main.async { tv.scrollToTarget() }
        }
        if c.focusRequest != ws.peekFocus {
            c.focusRequest = ws.peekFocus
            DispatchQueue.main.async { tv.takeFocus() }
        }
    }

    /// Focus goes back to where it was before the drawer took it.
    static func dismantleNSView(_ host: NSView, coordinator c: Coordinator) {
        guard let tv = c.textView, let w = tv.window, w.firstResponder === tv else { return }
        let back = tv.returnFocusTo
        DispatchQueue.main.async {
            if let v = back as? NSView, v.window === w { w.makeFirstResponder(v) }
        }
    }

    @MainActor
    final class Coordinator {
        var textView: PeekTextView?
        var gutter: PeekGutterView?
        var documentID: UUID?
        var styleVersion = -1
        var shownItem: String?
        var focusRequest = -1
    }

    /// The document's text in the editor's font, spacing and token colors.
    static func highlighted(_ doc: SourceDocument) -> NSAttributedString {
        let font = Theme.codeFont
        let italic = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        let para = NSMutableParagraphStyle()
        para.lineHeightMultiple = Prefs.lineSpacing
        para.tabStops = []
        para.defaultTabInterval = font.advancement(forGlyph: font.glyph(withName: "space")).width * CGFloat(Prefs.tabWidth)
        let attr = NSMutableAttributedString(string: doc.text, attributes: [.font: font, .foregroundColor: Theme.text, .paragraphStyle: para])
        let len = attr.length
        attr.beginEditing()
        for t in doc.syntax.tokens where t.range.length > 0 && NSMaxRange(t.range) <= len {
            attr.addAttribute(.foregroundColor, value: Theme.color(t.kind), range: t.range)
            if t.kind == .docComment || t.kind == .comment { attr.addAttribute(.font, value: italic, range: t.range) }
        }
        attr.endEditing()
        return attr
    }
}

final class PeekTextView: NSTextView {
    weak var ws: Workspace?
    var lines = LineIndex("" as NSString)
    /// The peeked lines, zero-based.
    var targetLines: ClosedRange<Int>?
    var steps = false
    /// What had keyboard focus before the drawer took it.
    weak var returnFocusTo: NSResponder?
    private var focusPending = false

    /// Moves keyboard focus into the drawer, once it is in a window.
    func takeFocus() {
        guard let w = window else { focusPending = true; return }
        guard w.firstResponder !== self else { return }
        returnFocusTo = w.firstResponder
        w.makeFirstResponder(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard focusPending, window != nil else { return }
        focusPending = false
        DispatchQueue.main.async { [weak self] in self?.takeFocus() }
    }

    /// The line fragment of a zero-based line, in the view's coordinates.
    func rect(ofLine line: Int) -> NSRect? {
        guard let lm = layoutManager, line < lines.starts.count, lm.numberOfGlyphs > 0 else { return nil }
        let glyph = lm.glyphIndexForCharacter(at: min(lines.starts[line], max(0, (textStorage?.length ?? 1) - 1)))
        var r = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        r.origin.y += textContainerOrigin.y
        return r
    }

    /// Puts the peeked line a third of the way down the drawer. Before the drawer has been given
    /// its size there is nothing to measure against, so the scroll is tried again shortly.
    func scrollToTarget(attempt: Int = 0) {
        guard let target = targetLines, let clip = enclosingScrollView?.contentView, let lm = layoutManager, let tc = textContainer else { return }
        let visible = clip.bounds.height
        guard visible > 40 else {
            if attempt < 20 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in self?.scrollToTarget(attempt: attempt + 1) } }
            return
        }
        lm.ensureLayout(for: tc)
        sizeToFit()
        guard let r = rect(ofLine: target.lowerBound) else { return }
        let y = max(0, min(r.minY - visible * 0.33, max(0, frame.height - visible)))
        clip.setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: y))
        enclosingScrollView?.reflectScrolledClipView(clip)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let target = targetLines, let a = self.rect(ofLine: target.lowerBound), let b = self.rect(ofLine: target.upperBound) else { return }
        let band = NSRect(x: bounds.minX, y: a.minY, width: bounds.width, height: b.maxY - a.minY)
        guard band.intersects(rect) else { return }
        Theme.target.setFill()
        band.fill(using: .sourceOver)
    }

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        guard plain, let ws else { super.keyDown(with: event); return }
        switch event.keyCode {
        case 36, 76: MainActor.assumeIsolated { ws.openPeeked() }
        case 53: MainActor.assumeIsolated { ws.closePeek() }
        case 125 where steps: MainActor.assumeIsolated { ws.stepPeek(1) }
        case 126 where steps: MainActor.assumeIsolated { ws.stepPeek(-1) }
        default: super.keyDown(with: event)
        }
    }
}

/// Line numbers beside the drawer's text.
final class PeekGutterView: NSView {
    static let width: CGFloat = 52
    private weak var textView: PeekTextView?
    var targetLines: ClosedRange<Int>?

    init(textView: PeekTextView) {
        self.textView = textView
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    @objc func redraw() { needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        Theme.gutter.setFill()
        bounds.fill()
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer, lm.numberOfGlyphs > 0 else { return }
        let visible = tv.visibleRect
        let font = NSFont.monospacedDigitSystemFont(ofSize: max(9, Theme.codeFont.pointSize - 2), weight: .regular)
        let glyphs = lm.glyphRange(forBoundingRect: visible.offsetBy(dx: 0, dy: -tv.textContainerOrigin.y), in: tc)
        var glyph = glyphs.location
        while glyph < NSMaxRange(glyphs) {
            var range = NSRange()
            let frag = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &range)
            let line = tv.lines.position(of: lm.characterIndexForGlyph(at: glyph)).line
            let y = frag.minY + tv.textContainerOrigin.y - visible.minY
            let isTarget = targetLines?.contains(line) ?? false
            if isTarget {
                Theme.target.setFill()
                NSRect(x: 0, y: y, width: bounds.width, height: frag.height).fill(using: .sourceOver)
            }
            let text = NSAttributedString(string: String(line + 1), attributes: [
                .font: font, .foregroundColor: isTarget ? Theme.text : Theme.gutterText,
            ])
            let size = text.size()
            text.draw(at: NSPoint(x: bounds.width - size.width - 10, y: y + (frag.height - size.height) / 2))
            glyph = NSMaxRange(range)
        }
    }
}

/// Marks a context pane row whose place the drawer is showing, and offers Peek on hover.
struct PeekRow: ViewModifier {
    let ws: Workspace
    /// The places the row stands for.
    let locations: [CodeLocation]
    let peek: () -> Void
    @State private var hovering = false

    func body(content: Content) -> some View {
        let shown = ws.peek.map { locations.contains($0.current.location) } ?? false
        content
            .background(shown ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: Radius.tag, style: .continuous))
            .overlay(alignment: .trailing) {
                if hovering {
                    Button(action: peek) {
                        Image(systemName: "eye").font(.caption)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.thickMaterial, in: RoundedRectangle(cornerRadius: Radius.tag, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("Peek: show this place in a drawer under the editor (or ⌥-click the row)")
                }
            }
            .onHover { hovering = $0 }
    }
}

extension View {
    /// Adds the Peek affordance to a caller, callee or reference row.
    func peekRow(_ ws: Workspace, at locations: [CodeLocation], peek: @escaping () -> Void) -> some View {
        modifier(PeekRow(ws: ws, locations: locations, peek: peek))
    }
}

/// Keys that act on the peek drawer from anywhere in its window.
enum PeekKeys {
    @MainActor static func handle(_ event: NSEvent, ws: Workspace) -> Bool {
        guard ws.peek != nil, ws.palette == nil, ws.commentDraft == nil else { return false }
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty, event.keyCode == 53 else { return false }
        ws.closePeek()
        return true
    }
}
