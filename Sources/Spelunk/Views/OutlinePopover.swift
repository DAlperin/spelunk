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
    @State private var selection = 0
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
                .onSubmit {
                    if rows.indices.contains(selection) { go(rows[selection].item) }
                    else if let first = rows.first { go(first.item) }
                }
                .onKeyPress(.downArrow) { move(1, count: rows.count); return .handled }
                .onKeyPress(.upArrow) { move(-1, count: rows.count); return .handled }
                .onKeyPress(.escape) { ws.showOutline = false; return .handled }
                .padding(10)
            Divider()
            if rows.isEmpty {
                PaneHint("No item matches.")
                Spacer(minLength: 0)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                                Button { go(row.item) } label: { label(row, selected: idx == selection) }
                                    .buttonStyle(.plain)
                                    .id(row.id)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .onAppear {
                        if let c = current, let idx = rows.firstIndex(where: { $0.id == c.id }) {
                            selection = idx
                            proxy.scrollTo(c.id, anchor: .center)
                        }
                    }
                    .onChange(of: selection) {
                        if rows.indices.contains(selection) { proxy.scrollTo(rows[selection].id, anchor: .center) }
                    }
                }
            }
        }
        .frame(width: 400, height: min(520, CGFloat(max(rows.count, 4)) * 22 + 60))
        .onAppear { filterFocused = true }
        .onChange(of: filter) { selection = 0 }
    }

    private func move(_ delta: Int, count: Int) {
        guard count > 0 else { return }
        selection = (selection + delta + count) % count
    }

    private func label(_ row: Row, selected: Bool) -> some View {
        let item = row.item
        return HStack(spacing: 6) {
            Text(item.kind.symbolGlyph).font(.tagMono).foregroundStyle(selected ? .white : Tint.info).frame(width: 26)
            Text(Self.name(item)).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle)
            if item.isTest { Tag("test", tint: selected ? .white : ChangeTier.tests.color) }
            Spacer(minLength: 8)
            Text(verbatim: item.lineCount > 1 ? "\(item.range.start.line + 1)–\(item.range.end.line + 1)" : "\(item.range.start.line + 1)")
                .font(.caption.monospacedDigit()).foregroundStyle(selected ? .white.opacity(0.8) : .secondary)
                .help("Lines \(item.range.start.line + 1) to \(item.range.end.line + 1), \(item.lineCount) line\(item.lineCount == 1 ? "" : "s")")
        }
        .foregroundStyle(selected ? .white : .primary)
        .padding(.leading, CGFloat(row.depth) * 14 + 4).padding(.trailing, 8)
        .frame(height: 22)
        .background(selected ? Color.accentColor : (item.id == current?.id ? Color.accentColor.opacity(0.18) : .clear),
                    in: RoundedRectangle(cornerRadius: Radius.tag, style: .continuous))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }

    private func go(_ item: OutlineItem) {
        ws.showOutline = false
        ws.open(CodeLocation(path: document.path, range: item.nameRange))
    }
}
