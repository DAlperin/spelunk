import Foundation

/// Parsed `#query` for workspace symbol search, supporting bare names (`#item`) and qualified
/// paths (`#module::item`, `#a::b::item`, `#Type::method`, `#Type.method`, `#module::`).
struct WorkspaceSymbolQuery: Equatable, Sendable {
    var raw: String
    var qualifiers: [String]
    var item: String

    /// True when the user supplied at least one module/type qualifier.
    var isQualified: Bool { !qualifiers.isEmpty }

    static func parse(_ text: String) -> WorkspaceSymbolQuery {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return WorkspaceSymbolQuery(raw: "", qualifiers: [], item: "") }

        let sep: String
        if trimmed.contains("::") {
            sep = "::"
        } else if trimmed.contains(".") {
            sep = "."
        } else {
            return WorkspaceSymbolQuery(raw: trimmed, qualifiers: [], item: trimmed)
        }

        let parts = trimmed.components(separatedBy: sep)
        let trailingSep = trimmed.hasSuffix(sep)
        let cleaned = parts.map { $0.trimmingCharacters(in: .whitespaces) }
        if trailingSep {
            var quals = cleaned.filter { !$0.isEmpty }
            if sep == "::", quals.count > 1, quals.first == "crate" { quals.removeFirst() }
            return WorkspaceSymbolQuery(raw: trimmed, qualifiers: quals, item: "")
        }
        let item = cleaned.last ?? ""
        var quals = cleaned.dropLast().filter { !$0.isEmpty }
        if sep == "::", quals.first == "crate", (!item.isEmpty || quals.count > 1) { quals.removeFirst() }
        return WorkspaceSymbolQuery(raw: trimmed, qualifiers: quals, item: item)
    }

    /// The string to send to an LSP `workspace/symbol` request.
    /// Most language servers match only the symbol name, not `module::item`.
    var lspQuery: String {
        if !item.isEmpty { return item }
        return qualifiers.last ?? raw
    }

    /// Module-like path segments derived from a repository-relative file path.
    /// E.g., `crates/server/src/tables/attachment.rs` -> `["crates", "server", "src", "tables", "attachment"]`,
    /// with `mod`/`lib`/`index`/`__init__` omitted as redundant leaf stems.
    static func pathSegments(of path: String) -> [String] {
        var comps = path.split(separator: "/").map(String.init)
        guard let last = comps.popLast() else { return [] }
        let stem = (last as NSString).deletingPathExtension
        if !stem.isEmpty && !["mod", "lib", "index", "__init__"].contains(stem.lowercased()) {
            comps.append(stem)
        }
        return comps
    }

    /// Qualifier segments derived from an LSP container name (e.g. `crate::tables::Attachment` or `impl Foo for Bar`).
    static func containerSegments(of container: String?) -> [String] {
        guard let container, !container.isEmpty else { return [] }
        return container
            .replacingOccurrences(of: "::", with: "/")
            .replacingOccurrences(of: ".", with: "/")
            .split(whereSeparator: { $0 == "/" || $0 == " " || $0 == "<" || $0 == ">" })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    /// Scores a candidate symbol against this query, returning nil when it does not match.
    /// Higher scores rank earlier.
    func matchScore(name: String, container: String?, path: String) -> Int? {
        // Split candidate `name` in case the LSP or outline returned a qualified name like `Engine::bump`.
        let nameParts = name.contains("::") ? name.components(separatedBy: "::")
            : name.contains(".") ? name.components(separatedBy: ".") : [name]
        let leafName = nameParts.last ?? name
        let nameQuals = nameParts.count > 1 ? Array(nameParts.dropLast()) : []

        var score = 0
        if !item.isEmpty {
            let itemLower = item.lowercased()
            let leafLower = leafName.lowercased()
            if leafLower == itemLower {
                score += 200
            } else if leafLower.hasPrefix(itemLower) {
                score += 120 + itemLower.count
            } else if let s = Fuzzy.score(itemLower, leafLower) {
                score += s
            } else {
                return nil
            }
            if leafName.contains(item) && item.contains(where: \.isUppercase) {
                score += 20
            }
        }

        if !qualifiers.isEmpty {
            let pathSegs = Self.pathSegments(of: path)
            let containerSegs = Self.containerSegments(of: container) + nameQuals
            // Try matching against container segments, path segments, and combined path + container segments.
            let combined = pathSegs + containerSegs
            guard let qualScore = Self.matchQualifiers(qualifiers, in: containerSegs, bonus: 60)
                    ?? Self.matchQualifiers(qualifiers, in: combined, bonus: 0) else {
                return nil
            }
            score += qualScore
        }

        return score
    }

    /// Matches every qualifier in order against `segments`. Returns nil if any qualifier does not match.
    static func matchQualifiers(_ qualifiers: [String], in segments: [String], bonus: Int) -> Int? {
        guard !segments.isEmpty else { return nil }
        let lowerSegs = segments.map { $0.lowercased() }
        var pos = 0
        var total = bonus

        for q in qualifiers {
            let ql = q.lowercased()
            var matchedAt: Int?
            var bestSegScore = Int.min

            // Search from `pos` forward; prefer exact or prefix segment matches.
            for i in pos..<lowerSegs.count {
                let seg = lowerSegs[i]
                let s: Int?
                if seg == ql {
                    s = 100
                } else if seg.hasPrefix(ql) {
                    s = 65
                } else if seg.contains(ql) {
                    s = 40
                } else if let fs = Fuzzy.score(ql, seg) {
                    s = max(5, fs)
                } else {
                    s = nil
                }
                if let s, s > bestSegScore {
                    bestSegScore = s
                    matchedAt = i
                    if s == 100 { break }
                }
            }
            guard let idx = matchedAt else { return nil }
            total += bestSegScore
            // Prefer qualifiers closer to the end (innermost module / direct container).
            if idx == lowerSegs.count - 1 { total += 15 }
            pos = idx + 1
        }
        return total
    }
}

/// A unified workspace symbol hit from an LSP server or tree-sitter outline fallback.
struct WorkspaceSymbolHit: Identifiable, Sendable {
    var name: String
    var container: String?
    var location: CodeLocation
    var source: IntelSource
    var score: Int

    var id: String { "\(location.path):\(location.line):\(name)" }
}

extension Workspace {
    /// Searches workspace symbols across usable language servers and tree-sitter outlines,
    /// supporting both `#item` and qualified `#module::item` queries.
    func searchWorkspaceSymbols(_ rawQuery: String) async -> [WorkspaceSymbolHit] {
        let parsed = WorkspaceSymbolQuery.parse(rawQuery)
        guard !parsed.raw.isEmpty else { return [] }

        // Prefer the server for the open file, then any other usable language server.
        let orderedServers: [LanguageServer] = {
            var list: [LanguageServer] = []
            if let doc = document, let s = server(for: doc.path), s.status.isUsable { list.append(s) }
            for s in servers where s.status.isUsable && !list.contains(where: { $0 === s }) { list.append(s) }
            return list
        }()

        var hits: [WorkspaceSymbolHit] = []
        var seen: Set<String> = []

        func append(_ hit: WorkspaceSymbolHit) {
            let key = "\(hit.location.path)#\(hit.location.line)#\(hit.name)"
            guard seen.insert(key).inserted else { return }
            hits.append(hit)
        }

        // 1. Ask usable LSP servers using the unqualified item name so `module::item` matches.
        if !orderedServers.isEmpty {
            let lspQ = parsed.lspQuery
            for srv in orderedServers {
                if Task.isCancelled { return [] }
                if let syms = try? await srv.workspaceSymbols(lspQ) {
                    for s in syms {
                        guard let score = parsed.matchScore(name: s.name, container: s.container, path: s.location.path) else { continue }
                        append(WorkspaceSymbolHit(name: s.name, container: s.container, location: s.location,
                                                  source: srv.spec.source, score: score + 30))
                    }
                }
            }
        }

        if Task.isCancelled { return [] }

        // 2. Tree-sitter / outline fallback: always used when no LSP is usable, or when a qualified
        // query got few LSP results (e.g. LSP truncated results for a common item name like `new`,
        // or the user typed `module::` to list items in a module).
        if orderedServers.isEmpty || (parsed.isQualified && hits.count < 20) {
            let fallback = await syntaxWorkspaceSymbols(parsed)
            for h in fallback { append(h) }
        }

        return hits.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.location.path != b.location.path ? a.location.path < b.location.path : a.location.line < b.location.line
        }.prefix(100).map { $0 }
    }

    /// Finds matching outline declarations using file paths and text search.
    private func syntaxWorkspaceSymbols(_ query: WorkspaceSymbolQuery) async -> [WorkspaceSymbolHit] {
        var candidatePaths: [String] = []
        if query.isQualified {
            // Find files whose path matches the qualifiers (e.g. `attachment` -> `.../attachment.rs`).
            let matchedFiles = allFiles.compactMap { path -> (String, Int)? in
                let segs = WorkspaceSymbolQuery.pathSegments(of: path)
                guard let s = WorkspaceSymbolQuery.matchQualifiers(query.qualifiers, in: segs, bonus: 0) else { return nil }
                return (path, s)
            }.sorted { $0.1 > $1.1 }.prefix(40).map(\.0)
            candidatePaths.append(contentsOf: matchedFiles)
        }

        // Also grep for the item name across the workspace to catch `Type::method` where `Type`
        // is an enclosing struct/impl rather than a file name.
        if !query.item.isEmpty {
            let near = document?.path ?? ""
            let defs = await intel.syntaxDefinitions(name: query.item, near: near, prefixMatch: true)
            for loc in defs where !candidatePaths.contains(loc.path) {
                candidatePaths.append(loc.path)
            }
        }

        guard !candidatePaths.isEmpty else { return [] }
        let loaded = await docs.documents(candidatePaths.prefix(60))
        if Task.isCancelled { return [] }

        var out: [WorkspaceSymbolHit] = []
        for path in candidatePaths.prefix(60) {
            guard let doc = loaded[path] else { continue }
            for item in doc.syntax.flatOutline {
                guard item.kind != .impl else { continue }
                let container = item.parent.map { $0.kind == .impl ? $0.name : $0.qualifiedName }
                guard let score = query.matchScore(name: item.name, container: container, path: path) else { continue }
                out.append(WorkspaceSymbolHit(
                    name: item.name,
                    container: container,
                    location: CodeLocation(path: path, range: item.nameRange),
                    source: .treeSitter,
                    score: score
                ))
            }
        }
        return out
    }
}
