import Foundation

/// Formats pending review comments / local review notes as Markdown suitable for sharing or
/// pasting back to a coding agent.
enum ReviewNotesExport {
    /// Builds a Markdown summary of `comments`, grouped by file and sorted by line number.
    /// `snippet` optionally returns the source lines (1-based `start...end`) for a comment.
    static func markdown(
        title: String,
        targetLabel: String,
        comments: [PendingComment],
        snippet: (PendingComment) -> String? = { _ in nil }
    ) -> String {
        guard !comments.isEmpty else { return "" }
        var lines: [String] = []
        let heading = title.isEmpty ? targetLabel : "\(title) (\(targetLabel))"
        lines.append("## Review notes: \(heading)")
        lines.append("")

        let sorted = comments.sorted { a, b in
            if a.path != b.path { return a.path < b.path }
            let aStart = a.startLine ?? a.line
            let bStart = b.startLine ?? b.line
            return aStart != bStart ? aStart < bStart : a.line < b.line
        }

        var currentPath = ""
        for c in sorted {
            if c.path != currentPath {
                if !currentPath.isEmpty { lines.append("") }
                currentPath = c.path
                lines.append("### `\(c.path)`")
                lines.append("")
            }
            let loc: String
            if let start = c.startLine, start < c.line {
                loc = "`\(c.path):\(start)-\(c.line)`"
            } else {
                loc = "`\(c.path):\(c.line)`"
            }
            let sideTag = c.side == "LEFT" ? " *(before)*" : ""
            lines.append("- **\(loc)**\(sideTag)")
            if let code = snippet(c)?.trimmingCharacters(in: .newlines), !code.isEmpty {
                let ext = (c.path as NSString).pathExtension.lowercased()
                lines.append("  ```\(ext)")
                for l in code.split(separator: "\n", omittingEmptySubsequences: false) {
                    lines.append("  \(l)")
                }
                lines.append("  ```")
            }
            let bodyLines = c.body.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: "\n", omittingEmptySubsequences: false)
            for l in bodyLines {
                lines.append("  \(l)")
            }
            lines.append("")
        }

        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }
}
