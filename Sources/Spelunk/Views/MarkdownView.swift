import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// A markdown file rendered as a page, with a find bar (⌘F) above it.
struct MarkdownPreview: View {
    let ws: Workspace
    let document: SourceDocument
    @State private var find = PageFind()

    var body: some View {
        VStack(spacing: 0) {
            if find.visible {
                PageFindBar(find: find)
                Divider()
            }
            MarkdownView(ws: ws, document: document, find: find)
        }
    }
}

/// A markdown file rendered as a page. Images and other relative references load from the
/// repository; links to repository files open them in the editor, and web links open in the browser.
/// The page runs no scripts of its own.
struct MarkdownView: NSViewRepresentable {
    let ws: Workspace
    let document: SourceDocument
    let find: PageFind

    func makeCoordinator() -> Coordinator { Coordinator(ws: ws, find: find) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(context.coordinator.files, forURLScheme: RepoFileScheme.name)
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        // The page is read-only, so Writing Tools' rewrite offers on a selection have nothing to act on.
        config.writingToolsBehavior = .none
        let web = FindableWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.underPageBackgroundColor = Theme.background
        web.allowsMagnification = true
        web.find = find
        find.web = web
        context.coordinator.show(document, in: web)
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.ws = ws
        context.coordinator.show(document, in: web)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var ws: Workspace
        let find: PageFind
        let files: RepoFileScheme
        private var shown: (path: String, html: String)?
        private var restoreScroll: Double?
        /// A `#fragment` to scroll to once the page loads.
        var pendingFragment: String?

        init(ws: Workspace, find: PageFind) {
            self.ws = ws
            self.find = find
            files = RepoFileScheme(root: ws.root)
        }

        func show(_ doc: SourceDocument, in web: WKWebView) {
            let html = MarkdownPage.html(body: MarkdownHTML.render(doc.text))
            if let s = shown, s.path == doc.path, s.html == html { return }
            let samePage = shown?.path == doc.path
            shown = (doc.path, html)
            let load = { _ = web.loadHTMLString(html, baseURL: RepoFileScheme.url(for: doc.path)) }
            if samePage {
                web.evaluateJavaScript("window.scrollY") { [weak self] y, _ in
                    self?.restoreScroll = y as? Double
                    load()
                }
            } else {
                restoreScroll = nil
                load()
            }
        }

        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
            if let y = restoreScroll {
                restoreScroll = nil
                web.evaluateJavaScript("window.scrollTo(0, \(y))")
            } else if let f = pendingFragment {
                pendingFragment = nil
                let id = f.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
                web.evaluateJavaScript("document.getElementById('\(id)')?.scrollIntoView()")
            }
            find.pageLoaded()
        }

        func webView(_ web: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard action.navigationType == .linkActivated, let url = action.request.url else { return decisionHandler(.allow) }
            if url.scheme == RepoFileScheme.name {
                let path = RepoFileScheme.path(of: url)
                if path == shown?.path { return decisionHandler(.allow) }
                decisionHandler(.cancel)
                openRepoPath(path, fragment: url.fragment)
            } else {
                decisionHandler(.cancel)
                NSWorkspace.shared.open(url)
            }
        }

        private func openRepoPath(_ path: String, fragment: String?) {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: ws.root.appendingPathComponent(path).path, isDirectory: &isDir) else {
                ws.statusMessage = "\(path) is not in the repository"
                return
            }
            if isDir.boolValue {
                ws.statusMessage = "\(path) is a folder"
                return
            }
            if let fragment, SourceLanguage.from(path: path) == .markdown { pendingFragment = fragment }
            ws.open(CodeLocation(path: path, range: SourceRange(line: 0)), reason: .browse)
        }
    }
}

/// Serves repository files to the markdown page under `spelunk-repo://repo/<path>`.
final class RepoFileScheme: NSObject, WKURLSchemeHandler {
    static let name = "spelunk-repo"
    let root: URL

    init(root: URL) { self.root = root.standardizedFileURL }

    static func url(for path: String) -> URL? {
        var c = URLComponents()
        c.scheme = name
        c.host = "repo"
        c.path = "/" + path
        return c.url
    }

    static func path(of url: URL) -> String {
        String(url.path(percentEncoded: false).drop { $0 == "/" })
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let file = root.appendingPathComponent(Self.path(of: url)).standardizedFileURL
        guard file.path.hasPrefix(root.path + "/"), let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil))
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

/// The page around rendered markdown, in the editor's colors for light and dark.
enum MarkdownPage {
    static func html(body: String) -> String {
        "<!doctype html><html><head><meta charset=\"utf-8\"><style>\(css)</style></head><body><article>\(body)</article></body></html>"
    }

    private static func hex(_ c: NSColor, dark: Bool) -> String {
        var out = "#000"
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            guard let s = c.usingColorSpace(.sRGB) else { return }
            let v = [s.redComponent, s.greenComponent, s.blueComponent].map { Int(($0 * 255).rounded()) }
            out = s.alphaComponent < 1
                ? "rgba(\(v[0]),\(v[1]),\(v[2]),\(String(format: "%.3f", s.alphaComponent)))"
                : String(format: "#%02x%02x%02x", v[0], v[1], v[2])
        }
        return out
    }

    private static func palette(dark: Bool) -> String {
        var vars = [
            "--text: \(hex(Theme.text, dark: dark))",
            "--bg: \(hex(Theme.background, dark: dark))",
            "--muted: \(hex(Theme.gutterText, dark: dark))",
            "--code-bg: \(hex(Theme.gutter, dark: dark))",
            "--link: \(hex(Theme.color(.function), dark: dark))",
            "--border: \(dark ? "rgba(255,255,255,0.12)" : "rgba(0,0,0,0.12)")",
        ]
        for k in TokenKind.allCases where k != .plain && k != .operatorToken {
            vars.append("--tok-\(k.rawValue): \(hex(Theme.color(k), dark: dark))")
        }
        return vars.joined(separator: "; ")
    }

    private static let css: String = {
        let tokens = TokenKind.allCases.filter { $0 != .plain && $0 != .operatorToken }
            .map { ".tok-\($0.rawValue) { color: var(--tok-\($0.rawValue)); }" }.joined(separator: "\n")
        return """
        :root { \(palette(dark: false)); color-scheme: light dark; }
        @media (prefers-color-scheme: dark) { :root { \(palette(dark: true)); } }
        html { background: var(--bg); }
        body { margin: 0; color: var(--text); background: var(--bg);
               font: 14px/1.6 -apple-system, BlinkMacSystemFont, sans-serif; -webkit-font-smoothing: antialiased; }
        article { max-width: 860px; margin: 0 auto; padding: 28px 40px 80px; }
        h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.5em 0 0.6em; font-weight: 600; }
        h1 { font-size: 2em; padding-bottom: 0.3em; border-bottom: 1px solid var(--border); }
        h2 { font-size: 1.5em; padding-bottom: 0.3em; border-bottom: 1px solid var(--border); }
        h3 { font-size: 1.25em; } h4 { font-size: 1em; } h5 { font-size: 0.875em; } h6 { font-size: 0.85em; color: var(--muted); }
        article > :first-child, article > :first-child > :first-child { margin-top: 0; }
        p, ul, ol, blockquote, pre, table, details { margin: 0 0 16px; }
        a { color: var(--link); text-decoration: none; }
        a:hover { text-decoration: underline; }
        a.anchor { display: block; position: relative; top: -12px; visibility: hidden; }
        ul, ol { padding-left: 2em; }
        li + li { margin-top: 0.25em; }
        li:has(> input[type=checkbox]) { list-style: none; margin-left: -1.4em; }
        li > input[type=checkbox] { margin: 0 0.4em 0 0; vertical-align: middle; }
        blockquote { margin-left: 0; padding: 0 1em; color: var(--muted); border-left: 0.25em solid var(--border); }
        hr { height: 1px; border: 0; background: var(--border); margin: 24px 0; }
        code, pre { font-family: "SF Mono", ui-monospace, Menlo, monospace; font-size: 12.5px; }
        code { background: var(--code-bg); padding: 0.15em 0.35em; border-radius: 4px; }
        pre { background: var(--code-bg); padding: 12px 14px; border-radius: 6px; overflow-x: auto; line-height: 1.45; }
        pre code { background: none; padding: 0; border-radius: 0; }
        table { border-collapse: collapse; display: block; width: max-content; max-width: 100%; overflow-x: auto; }
        th, td { border: 1px solid var(--border); padding: 6px 13px; }
        th { font-weight: 600; }
        tr:nth-child(2n) td { background: var(--code-bg); }
        img { max-width: 100%; }
        del { color: var(--muted); }
        details > summary { cursor: pointer; }
        ::highlight(spelunk-find) { background-color: rgba(255, 204, 0, 0.35); }
        ::highlight(spelunk-find-current) { background-color: #ffcc00; color: #000; }
        .footnotes { font-size: 0.875em; color: var(--muted); border-top: 1px solid var(--border); padding-top: 12px; }
        \(tokens)
        """
    }()
}
