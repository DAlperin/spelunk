import SwiftUI

/// The last crumb of the breadcrumb bar: the item the cursor is in. Clicking it opens the file's
/// outline as a popover.
struct OutlineCrumb: View {
    @Bindable var ws: Workspace
    let document: SourceDocument

    var body: some View {
        let current = ws.cursor.flatMap { document.syntax.enclosingItem(line: $0.line) }
        if !document.syntax.outline.isEmpty {
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
            Button { ws.showOutline.toggle() } label: {
                HStack(spacing: 3) {
                    if let current {
                        Text(current.qualifiedName).fontWeight(.medium)
                    } else {
                        Text("Outline").foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.down").font(.glyph).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(Color.secondary.opacity(ws.showOutline ? 0.22 : 0.1), in: RoundedRectangle(cornerRadius: Radius.tag, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("The items in this file")
            .popover(isPresented: $ws.showOutline, arrowEdge: .bottom) {
                OutlineList(ws: ws, document: document, current: current)
            }
        }
    }
}

/// A file's items, nested as they are in the file, with a filter. The item the cursor is in is
/// highlighted; choosing one goes to it.
struct OutlineList: View {
    @Bindable var ws: Workspace
    let document: SourceDocument
    let current: OutlineItem?
    @State private var filter = ""
    @FocusState private var filterFocused: Bool

    private struct Row: Identifiable {
        let item: OutlineItem
        let depth: Int
        var id: UUID { item.id }
    }

    private var rows: [Row] {
        var out: [Row] = []
        func walk(_ items: [OutlineItem], _ depth: Int) {
            for i in items {
                out.append(Row(item: i, depth: depth))
                walk(i.children, depth + 1)
            }
        }
        walk(document.syntax.outline, 0)
        let q = filter.trimmingCharacters(in: .whitespaces)
        // A filtered list is flat: matches lose the parents that did not match.
        return q.isEmpty ? out : out.filter { Self.name($0.item).localizedCaseInsensitiveContains(q) }.map { Row(item: $0.item, depth: 0) }
    }

    private static func name(_ item: OutlineItem) -> String { item.kind == .impl ? item.detail : item.name }

    var body: some View {
        let rows = rows
        VStack(spacing: 0) {
            TextField("Filter items", text: $filter)
                .textFieldStyle(.roundedBorder)
                .focused($filterFocused)
                .onSubmit { if let first = rows.first { go(first.item) } }
                .padding(10)
            Divider()
            if rows.isEmpty {
                PaneHint("No item matches.")
                Spacer(minLength: 0)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(rows) { row in
                                Button { go(row.item) } label: { label(row) }
                                    .buttonStyle(.plain)
                                    .id(row.id)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .onAppear { if let c = current { proxy.scrollTo(c.id, anchor: .center) } }
                }
            }
        }
        .frame(width: 400, height: min(520, CGFloat(max(rows.count, 4)) * 22 + 60))
        .onAppear { filterFocused = true }
    }

    private func label(_ row: Row) -> some View {
        let item = row.item
        return HStack(spacing: 6) {
            Text(item.kind.symbolGlyph).font(.tagMono).foregroundStyle(Tint.info).frame(width: 26)
            Text(Self.name(item)).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle)
            if item.isTest { Tag("test", tint: ChangeTier.tests.color) }
            Spacer(minLength: 8)
            Text(verbatim: item.lineCount > 1 ? "\(item.range.start.line + 1)–\(item.range.end.line + 1)" : "\(item.range.start.line + 1)")
                .font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                .help("Lines \(item.range.start.line + 1) to \(item.range.end.line + 1), \(item.lineCount) line\(item.lineCount == 1 ? "" : "s")")
        }
        .padding(.leading, CGFloat(row.depth) * 14 + 4).padding(.trailing, 8)
        .frame(height: 22)
        .background(item.id == current?.id ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: Radius.tag, style: .continuous))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }

    private func go(_ item: OutlineItem) {
        ws.showOutline = false
        ws.open(CodeLocation(path: document.path, range: item.nameRange))
    }
}
