import SwiftUI

/// The status bar's problem count: cargo clippy's state, and a popover that lists its diagnostics
/// and runs it.
struct ProblemsStatus: View {
    @Bindable var ws: Workspace

    var body: some View {
        Button { ws.showProblems.toggle() } label: { label }
            .buttonStyle(.plain)
            .help(help)
            .popover(isPresented: $ws.showProblems, arrowEdge: .top) {
                ProblemsList(ws: ws).frame(width: 460, height: ws.clippy.diagnostics.isEmpty ? 130 : 420)
            }
    }

    private var errors: Int { ws.clippy.diagnostics.filter { $0.level == .error }.count }

    @ViewBuilder private var label: some View {
        switch ws.clippy.state {
        case .idle:
            Text("Problems").foregroundStyle(.secondary)
        case .running(let s):
            HStack(spacing: 4) { ProgressView().controlSize(.mini); Text(verbatim: "clippy: \(s)").lineLimit(1).frame(maxWidth: 220) }
        case .done:
            let n = ws.clippy.diagnostics.count
            Label(n == 1 ? "1 problem" : "\(n) problems", systemImage: errors > 0 ? "xmark.octagon" : n > 0 ? "exclamationmark.triangle" : "checkmark.circle")
                .foregroundStyle(errors > 0 ? Tint.negative : n > 0 ? Tint.caution : .secondary)
        case .failed:
            Label("clippy failed", systemImage: "xmark.octagon").foregroundStyle(Tint.negative)
        }
    }

    private var help: String {
        switch ws.clippy.state {
        case .idle: "Problems from cargo clippy. Click to run it."
        case .running: "cargo clippy is running"
        case .done: "cargo clippy: \(errors) errors, \(ws.clippy.diagnostics.count - errors) warnings. Click to list them."
        case .failed(let e): e
        }
    }
}

/// cargo clippy's diagnostics, each a link to its place, with the buttons that run and cancel it.
struct ProblemsList: View {
    @Bindable var ws: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Problems").font(.headline)
                Spacer()
                if case .running = ws.clippy.state { Button("Cancel") { ws.clippy.cancel() } }
                Button("Run cargo clippy") { ws.clippy.run() }
            }
            .controlSize(.small)
            .padding(.horizontal, 12).padding(.vertical, 10)
            Divider()
            if ws.clippy.diagnostics.isEmpty {
                switch ws.clippy.state {
                case .done: PaneHint("cargo clippy found no problems.")
                case .running(let s): PaneHint("Running cargo clippy: \(s)")
                case .failed(let e): PaneHint("cargo clippy failed: \(e)")
                case .idle: PaneHint("Diagnostics from cargo clippy appear here and in the gutter.")
                }
                Spacer(minLength: 0)
            } else {
                List(ws.clippy.diagnostics) { d in
                    Button { ws.showProblems = false; ws.open(d.location) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: d.level == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                    .font(.caption).foregroundStyle(d.level == .error ? Tint.negative : Tint.caution)
                                Text(d.message).font(.callout).lineLimit(2)
                            }
                            Text(verbatim: "\(d.location.path):\(d.location.displayLine)\(d.code.map { " · \($0)" } ?? "")")
                                .font(.codeCaption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowSeparator(.hidden)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }
}
