import SwiftUI

/// The inspector's three tabs, always visible, each saying what it holds: a dot on Context when its
/// subject changed while another tab was showing, the number of code paths and a dot for one not
/// yet looked at, and how many Claude runs are going or finished unseen.
struct InspectorTabs: View {
    @Bindable var ws: Workspace
    /// The Context tab's subject when the tab was last showing.
    @State private var seenContext = ""
    /// The paths that existed when the Paths tab was last showing.
    @State private var seenPaths: Set<UUID> = []

    var body: some View {
        let pathIDs = Set(ws.traces.traces.map(\.id))
        HStack(spacing: 2) {
            tab(.context, help: "The symbol under the cursor, or the selected hunk's change context") {
                if ws.inspectorPane != .context, contextKey != seenContext { dot(Tint.info) }
            }
            tab(.paths, help: pathsHelp) {
                if !ws.traces.traces.isEmpty { count(ws.traces.traces.count) }
                if ws.inspectorPane != .paths, !pathIDs.isSubset(of: seenPaths) { dot(Tint.path) }
            }
            tab(.claude, help: claudeHelp) {
                let running = ws.runningJobs.count, unseen = ws.unseenJobs
                if running > 0 {
                    ProgressView().controlSize(.mini).scaleEffect(0.7).frame(width: 10, height: 10)
                    count(running)
                } else if unseen > 0 {
                    count(unseen)
                }
                if unseen > 0, ws.inspectorPane != .claude { dot(Tint.claude) }
            }
        }
        .padding(2)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .padding(.horizontal, 10).padding(.vertical, 8)
        .onChange(of: ws.inspectorPane, initial: true) { markSeen(pathIDs) }
        .onChange(of: contextKey) { if ws.inspectorPane == .context { seenContext = contextKey } }
        .onChange(of: pathIDs) { if ws.inspectorPane == .paths { seenPaths = pathIDs } }
    }

    /// Identifies what the Context tab is about: the symbol and the selected hunk.
    private var contextKey: String {
        (ws.context.map { "\($0.name)@\($0.path):\($0.pos.line)" } ?? "-") + "|" + (ws.changeContext?.hunkID ?? "-")
    }

    private func markSeen(_ pathIDs: Set<UUID>) {
        // The first time through, everything that already exists counts as seen.
        if seenContext.isEmpty || ws.inspectorPane == .context { seenContext = contextKey }
        if seenPaths.isEmpty || ws.inspectorPane == .paths { seenPaths = pathIDs }
    }

    private var pathsHelp: String {
        let n = ws.traces.traces.count
        var s = n == 0 ? "Code paths: none yet" : n == 1 ? "1 code path" : "\(n) code paths"
        if let t = ws.traces.active { s += "\nOpen: \(t.title)" }
        return s
    }

    private var claudeHelp: String {
        let running = ws.runningJobs, unseen = ws.unseenJobs
        var lines = ["Ask Claude, and every ask and generated path (⌘L)"]
        if !running.isEmpty { lines.append("\(running.count) running: " + running.map(\.question).joined(separator: "; ")) }
        if unseen > 0 { lines.append("\(unseen) finished since you last looked") }
        return lines.joined(separator: "\n")
    }

    private func tab<Badge: View>(_ pane: InspectorPane, help: String, @ViewBuilder badge: () -> Badge) -> some View {
        let selected = ws.inspectorPane == pane
        return Button { ws.inspectorPane = pane } label: {
            HStack(spacing: 4) {
                if pane == .claude { Image(systemName: "sparkles").font(.caption2).foregroundStyle(Tint.claude) }
                Text(pane.rawValue).font(.callout.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
                badge()
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 22)
            .background(selected ? Color.primary.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func count(_ n: Int) -> some View {
        Text(verbatim: String(n)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
    }

    private func dot(_ tint: Color) -> some View {
        Circle().fill(tint).frame(width: 6, height: 6)
    }
}
