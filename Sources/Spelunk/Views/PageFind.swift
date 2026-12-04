import AppKit
import SwiftUI
import WebKit

/// Find in a rendered page. Every match is highlighted and one of them is current; the page scrolls
/// to the current match and opens any collapsed `<details>` around it. Matching ignores case.
@MainActor @Observable
final class PageFind {
    var visible = false
    var query = ""
    private(set) var count = 0
    /// The current match, counted from 1; 0 when there is none.
    private(set) var current = 0
    /// Changes each time the find field should take focus and select its text.
    private(set) var focusRequest = 0
    @ObservationIgnored weak var web: WKWebView?

    func show(query q: String? = nil) {
        if let q { query = q }
        visible = true
        focusRequest += 1
        run(step: 0)
    }

    /// Hides the bar, clears the highlights, and leaves the current match selected in the page.
    func hide() {
        guard visible else { return }
        visible = false
        web?.callAsyncJavaScript(Self.clearScript, arguments: [:], in: nil, in: .page)
        if let web { web.window?.makeFirstResponder(web) }
    }

    func next() { visible ? run(step: 1) : show() }
    func previous() { visible ? run(step: -1) : show() }

    /// Searches again after the page reloads.
    func pageLoaded() {
        if visible { run(step: 0) }
    }

    /// Searches for `query` when it differs from the last search; otherwise moves the current match
    /// by `step`.
    func run(step: Int) {
        guard let web else { return }
        web.callAsyncJavaScript(Self.findScript, arguments: ["q": query, "step": step], in: nil, in: .page) { [weak self] result in
            guard let self, case .success(let v) = result, let a = v as? [Any], a.count == 2 else { return }
            count = (a[0] as? NSNumber)?.intValue ?? 0
            current = (a[1] as? NSNumber)?.intValue ?? 0
        }
    }

    /// Puts the page's selected text in the find field.
    func useSelection() {
        web?.callAsyncJavaScript("return window.getSelection().toString()", arguments: [:], in: nil, in: .page) { [weak self] result in
            guard let self, case .success(let v) = result, let s = v as? String, !s.isEmpty else { return }
            show(query: String(s.prefix(500)))
        }
    }

    /// Matching runs over the page's text nodes joined end to end, so a match may cross inline
    /// markup such as `code` or emphasis. A new search makes the first match in view current.
    static let findScript = #"""
        let S = window.__spelunkFind, fresh = false;
        if (!S || S.q !== q) {
          fresh = true;
          S = window.__spelunkFind = { q, ranges: [], i: 0 };
          if (q) {
            const nodes = [];
            let text = '';
            const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
            for (let n; (n = w.nextNode());) { if (n.data.length) { nodes.push([n, text.length]); text += n.data; } }
            const locate = k => {
              let lo = 0, hi = nodes.length - 1;
              while (lo < hi) { const m = (lo + hi + 1) >> 1; if (nodes[m][1] <= k) lo = m; else hi = m - 1; }
              return nodes[lo];
            };
            const re = new RegExp(q.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'gi');
            for (let m; (m = re.exec(text)) && S.ranges.length < 5000;) {
              const a = locate(m.index), b = locate(m.index + m[0].length - 1);
              const r = document.createRange();
              r.setStart(a[0], m.index - a[1]);
              r.setEnd(b[0], m.index + m[0].length - b[1]);
              S.ranges.push(r);
            }
            S.i = Math.max(0, S.ranges.findIndex(r => r.getBoundingClientRect().bottom > 0));
          }
          CSS.highlights.set('spelunk-find', new Highlight(...S.ranges));
        }
        const n = S.ranges.length;
        if (!n) { CSS.highlights.delete('spelunk-find-current'); return [0, 0]; }
        if (!fresh) S.i = (S.i + step + n) % n;
        const r = S.ranges[S.i];
        for (let e = r.startContainer.parentElement; e; e = e.parentElement) {
          if (e.tagName === 'DETAILS' && !e.open) e.open = true;
        }
        CSS.highlights.set('spelunk-find-current', new Highlight(r));
        const box = r.getBoundingClientRect();
        if (box.top < 40 || box.bottom > window.innerHeight - 40) window.scrollBy(0, box.top - window.innerHeight / 3);
        return [n, S.i + 1];
        """#

    static let clearScript = #"""
        const S = window.__spelunkFind;
        CSS.highlights.clear();
        window.__spelunkFind = null;
        if (S && S.i >= 0 && S.ranges[S.i]) {
          const sel = window.getSelection();
          sel.removeAllRanges();
          sel.addRange(S.ranges[S.i]);
        }
        """#
}

/// The Edit menu's Find commands. They go to the focused code view or rendered page; from anywhere
/// else in the window they go to the open file.
@MainActor
enum FindCommand {
    static func send(_ action: NSTextFinder.Action, in window: NSWindow? = NSApp.keyWindow) {
        guard let w = window, let content = w.contentView else { return }
        let item = NSMenuItem()
        item.tag = action.rawValue
        let focused = w.firstResponder as? NSView
        // A code view's find bar sits in the code view's scroll view, so its field finds in that view.
        let ownTextView = (focused as? NSTextView).flatMap { $0.usesFindBar ? $0 : nil }
            ?? (focused?.enclosing(NSScrollView.self)?.documentView as? NSTextView).flatMap { $0.usesFindBar ? $0 : nil }
        if let tv = ownTextView {
            tv.performTextFinderAction(item)
        } else if let web = focused?.enclosing(FindableWebView.self) ?? content.firstSubview(ofType: FindableWebView.self) {
            web.performTextFinderAction(item)
        } else if let tv = content.firstSubview(ofType: SourceTextView.self) {
            w.makeFirstResponder(tv)
            tv.performTextFinderAction(item)
        }
    }
}

private extension NSView {
    func enclosing<T: NSView>(_ t: T.Type) -> T? {
        var v: NSView? = self
        while let c = v { if let m = c as? T { return m }; v = c.superview }
        return nil
    }
}

/// A web view that answers the Edit menu's Find commands with a `PageFind`.
final class FindableWebView: WKWebView {
    weak var find: PageFind?

    override func performTextFinderAction(_ sender: Any?) {
        perform(tag: (sender as? NSValidatedUserInterfaceItem)?.tag ?? 0)
    }

    @objc func performFindPanelAction(_ sender: Any?) {
        perform(tag: (sender as? NSValidatedUserInterfaceItem)?.tag ?? 0)
    }

    override func cancelOperation(_ sender: Any?) {
        if let find, find.visible { find.hide() } else { super.cancelOperation(sender) }
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(performTextFinderAction(_:)) || item.action == #selector(performFindPanelAction(_:)) {
            return find != nil && [1, 2, 3, 7, 11].contains(item.tag)
        }
        return super.validateUserInterfaceItem(item)
    }

    /// Tags are `NSTextFinder.Action` values, which `NSFindPanelAction` shares for these commands.
    private func perform(tag: Int) {
        guard let find else { return }
        switch NSTextFinder.Action(rawValue: tag) {
        case .showFindInterface: find.show()
        case .nextMatch: find.next()
        case .previousMatch: find.previous()
        case .setSearchString: find.useSelection()
        case .hideFindInterface: find.hide()
        default: break
        }
    }
}

/// The find bar above a rendered page.
struct PageFindBar: View {
    @Bindable var find: PageFind
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find in page", text: $find.query)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit {
                    if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { find.previous() } else { find.next() }
                    focused = true
                }
                .onExitCommand { find.hide() }
            if !find.query.isEmpty {
                Text(find.count == 0 ? "No matches" : "\(find.current) of \(find.count)\(find.count >= 5000 ? "+" : "")")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(find.count == 0 ? AnyShapeStyle(Tint.caution) : AnyShapeStyle(.secondary))
            }
            ControlGroup {
                Button { find.previous() } label: { Image(systemName: "chevron.left") }
                    .help("Previous match (⇧⌘G)")
                Button { find.next() } label: { Image(systemName: "chevron.right") }
                    .help("Next match (⌘G)")
            }
            .controlSize(.small)
            .fixedSize()
            .disabled(find.count == 0)
            Button("Done") { find.hide() }
                .controlSize(.small)
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .onChange(of: find.query) { find.run(step: 0) }
        .onChange(of: find.focusRequest, initial: true) {
            focused = true
            DispatchQueue.main.async { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
        }
    }
}
