import Foundation
import cmark_gfm
import cmark_gfm_extensions

/// Markdown to HTML with GitHub's extensions: tables, task lists, strikethrough, autolinks and
/// footnotes. Raw HTML in the source is kept, apart from the tags GitHub filters out. Headings get
/// GitHub-style ids so `#section` links work, and fenced code in a language the editor knows is
/// highlighted with the editor's token classes (`tok-keyword`, `tok-string`, ...).
enum MarkdownHTML {
    static func render(_ markdown: String) -> String {
        cmark_gfm_core_extensions_ensure_registered()
        let options = CMARK_OPT_UNSAFE | CMARK_OPT_FOOTNOTES | CMARK_OPT_GITHUB_PRE_LANG | CMARK_OPT_STRIKETHROUGH_DOUBLE_TILDE
        guard let parser = cmark_parser_new(options) else { return "" }
        defer { cmark_parser_free(parser) }
        for name in ["table", "strikethrough", "autolink", "tagfilter", "tasklist"] {
            if let ext = cmark_find_syntax_extension(name) { cmark_parser_attach_syntax_extension(parser, ext) }
        }
        cmark_parser_feed(parser, markdown, markdown.utf8.count)
        guard let root = cmark_parser_finish(parser) else { return "" }
        defer { cmark_node_free(root) }

        var headings: [UnsafeMutablePointer<cmark_node>] = []
        var codeBlocks: [UnsafeMutablePointer<cmark_node>] = []
        let iter = cmark_iter_new(root)
        while true {
            let ev = cmark_iter_next(iter)
            if ev == CMARK_EVENT_DONE { break }
            guard ev == CMARK_EVENT_ENTER, let node = cmark_iter_get_node(iter) else { continue }
            switch cmark_node_get_type(node) {
            case CMARK_NODE_HEADING: headings.append(node)
            case CMARK_NODE_CODE_BLOCK: codeBlocks.append(node)
            default: break
            }
        }
        cmark_iter_free(iter)

        var used: [String: Int] = [:]
        for h in headings {
            let base = slug(plainText(h))
            let n = used[base, default: 0]
            used[base] = n + 1
            let id = n == 0 ? base : "\(base)-\(n)"
            guard let anchor = cmark_node_new(CMARK_NODE_HTML_INLINE) else { continue }
            cmark_node_set_literal(anchor, "<a class=\"anchor\" id=\"\(escape(id))\"></a>")
            cmark_node_prepend_child(h, anchor)
        }
        for block in codeBlocks {
            let info = cmark_node_get_fence_info(block).map { String(cString: $0) } ?? ""
            let code = cmark_node_get_literal(block).map { String(cString: $0) } ?? ""
            let lang = info.split(separator: " ").first.map { String($0).lowercased() } ?? ""
            guard let highlighted = highlight(code, fence: lang), let html = cmark_node_new(CMARK_NODE_HTML_BLOCK) else { continue }
            cmark_node_set_literal(html, "<pre lang=\"\(escape(lang))\"><code>\(highlighted)</code></pre>\n")
            cmark_node_insert_before(block, html)
            cmark_node_free(block)
        }

        guard let out = cmark_render_html(root, options, cmark_parser_get_syntax_extensions(parser)) else { return "" }
        defer { free(out) }
        return String(cString: out)
    }

    /// GitHub's heading ids: lowercased, punctuation dropped, spaces as hyphens.
    static func slug(_ text: String) -> String {
        var out = ""
        for ch in text.lowercased() {
            if ch.isLetter || ch.isNumber || ch == "-" || ch == "_" { out.append(ch) } else if ch == " " { out.append("-") }
        }
        return out
    }

    private static func plainText(_ node: UnsafeMutablePointer<cmark_node>) -> String {
        var text = ""
        let iter = cmark_iter_new(node)
        while true {
            let ev = cmark_iter_next(iter)
            if ev == CMARK_EVENT_DONE { break }
            guard ev == CMARK_EVENT_ENTER, let n = cmark_iter_get_node(iter) else { continue }
            let t = cmark_node_get_type(n)
            if t == CMARK_NODE_TEXT || t == CMARK_NODE_CODE, let lit = cmark_node_get_literal(n) { text += String(cString: lit) }
        }
        cmark_iter_free(iter)
        return text
    }

    /// File extensions for fence languages whose name is not already one.
    private static let fenceAliases = [
        "rust": "rs", "python": "py", "javascript": "js", "typescript": "ts", "bash": "sh", "shell": "sh",
        "zsh": "sh", "console": "sh", "yml": "yaml", "c++": "cpp", "protobuf": "proto", "golang": "go",
    ]

    /// The code as HTML with token spans, or nil when the fence names no language the editor highlights.
    static func highlight(_ code: String, fence: String) -> String? {
        guard !fence.isEmpty else { return nil }
        let path = "fence." + (fenceAliases[fence] ?? fence)
        let language = SourceLanguage.from(path: path)
        guard language != .plain, language != .markdown else { return nil }
        let ns = code as NSString
        let tokens = SyntaxAnalyzer.analyze(code, language: language, path: path).tokens
            .filter { $0.kind != .plain && $0.kind != .operatorToken && $0.range.length > 0 }
            .sorted { $0.range.location < $1.range.location }
        var out = ""
        var at = 0
        for t in tokens where t.range.location >= at && NSMaxRange(t.range) <= ns.length {
            out += escape(ns.substring(with: NSRange(location: at, length: t.range.location - at)))
            out += "<span class=\"tok-\(t.kind.rawValue)\">\(escape(ns.substring(with: t.range)))</span>"
            at = NSMaxRange(t.range)
        }
        out += escape(ns.substring(from: at))
        return out
    }

    static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf8.count)
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(ch)
            }
        }
        return out
    }
}
