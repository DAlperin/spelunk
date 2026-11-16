import SwiftUI

/// The open code path above the editor: its steps as a strip to click through, and the current
/// step's note, edited in place.
struct PathBanner: View {
    @Bindable var ws: Workspace
    let trace: Trace

    var body: some View {
        let current = ws.traces.currentStep
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button { ws.showInspector = true; ws.inspectorPane = .paths } label: {
                    HStack(spacing: 6) {
                        Image(systemName: trace.isMarks ? "bookmark" : "point.topleft.down.to.point.bottomright.curvepath")
                        Text(trace.title).font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                    }
                    .foregroundStyle(Tint.path)
                    .contentShape(Rectangle())
                }
                .help(trace.title + "\nClick to show the path in the inspector")
                Spacer(minLength: 8)
                if !trace.steps.isEmpty {
                    StepStrip(ws: ws, trace: trace, current: current)
                }
                Button { ws.addCurrentToTrace() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.glyph)
                        Text("here")
                        KeyCap("⇧⌘T")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: Radius.box, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                    .contentShape(Rectangle())
                }
                .disabled(ws.document == nil)
                .help(current.map { "Add the cursor location after step \($0 + 1) (⇧⌘T)" } ?? "Add the cursor location as the last step (⇧⌘T)")
                .fixedSize()
                HStack(spacing: 2) {
                    Button { ws.playStep((current ?? 1) - 1) } label: { Image(systemName: "chevron.left") }
                        .disabled(trace.steps.isEmpty || current == 0).help("Previous step (⌥[)")
                    Button { ws.playStep((current ?? -1) + 1) } label: { Image(systemName: "chevron.right") }
                        .disabled((current ?? -1) + 1 >= trace.steps.count).help("Next step (⌥])")
                    Button { ws.closeCodePath() } label: { Image(systemName: "xmark") }
                        .help("Close the code path: hide its steps in the editor and the file tree")
                }
                .buttonStyle(.borderless)
                .fixedSize()
            }
            if let i = current, i < trace.steps.count {
                StepNoteRow(ws: ws, step: trace.steps[i], index: i, arrival: arrival(at: i))
                    .id(trace.steps[i].id)
            }
        }
        .buttonStyle(.plain)
        .font(.caption)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Tint.path.opacity(0.08))
    }

    /// How step `i` is reached from the one before it: the call found between them, else the way
    /// the step was recorded.
    private func arrival(at i: Int) -> String? {
        guard i > 0 else { return nil }
        let step = trace.steps[i], previous = trace.steps[i - 1]
        switch ws.activeConnectors()[safe: i - 1]?.kind {
        case .calls: return "called from " + previous.title
        case .calledBy: return "calls " + previous.title
        default:
            switch step.edge {
            case .start, .manual, .claude: return nil
            default: return step.edge.label
            }
        }
    }
}

/// A path's steps as numbered dots joined by lines, dashed where no call between two steps was found.
private struct StepStrip: View {
    let ws: Workspace
    let trace: Trace
    let current: Int?

    private static let dot: CGFloat = 18
    private static let link: CGFloat = 12

    var body: some View {
        let connectors = ws.activeConnectors()
        let n = CGFloat(trace.steps.count)
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(trace.steps.enumerated()), id: \.element.id) { i, step in
                        if i > 0 {
                            let inferred = connectors[safe: i - 1]?.kind == .inferred
                            Line().stroke(style: StrokeStyle(lineWidth: 1.5, dash: inferred ? [2, 2] : []))
                                .foregroundStyle(Tint.path.opacity(inferred ? 0.45 : 0.7))
                                .frame(width: Self.link, height: 1.5)
                        }
                        Button { ws.playStep(i) } label: {
                            StepDot(number: i + 1, current: i == current, verified: step.verified, size: Self.dot)
                        }
                        .help(Self.help(step, number: i + 1))
                        .keyboardShortcut(trace.isMarks ? Marks.key(i).map { KeyboardShortcut(KeyEquivalent($0), modifiers: .command) } : nil)
                        .id(step.id)
                    }
                }
                .padding(.vertical, 1)
            }
            .frame(maxWidth: n * Self.dot + (n - 1) * Self.link)
            .onChange(of: ws.traces.currentStepID, initial: true) {
                if let id = ws.traces.currentStepID { withAnimation { proxy.scrollTo(id, anchor: .center) } }
            }
        }
    }

    static func help(_ step: TraceStep, number: Int) -> String {
        var s = "\(number). \(step.title) · \(step.location.short)"
        if !step.note.isEmpty { s += "\n" + step.note }
        if !step.verified { s += "\nThis location could not be matched to a symbol" }
        return s
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.minX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return p
        }
    }
}

/// A step's number in a circle: filled for the current step, dashed for a location that was not
/// matched to a symbol.
struct StepDot: View {
    let number: Int
    let current: Bool
    var verified = true
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            Circle().strokeBorder(Tint.path.opacity(current ? 1 : 0.7), style: StrokeStyle(lineWidth: 1.5, dash: verified ? [] : [2, 2]))
                .background(Circle().fill(current ? Tint.path : .clear))
            Text(verbatim: String(number)).font(.system(size: size * 0.52, weight: .bold)).monospacedDigit()
                .foregroundStyle(current ? Color.white : Tint.path)
                .minimumScaleFactor(0.7)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
    }
}

/// The current step: its number, name, how it is reached, and its note as a field.
private struct StepNoteRow: View {
    @Bindable var ws: Workspace
    let step: TraceStep
    let index: Int
    let arrival: String?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: String(index + 1)).font(.callout.weight(.bold)).foregroundStyle(Tint.path)
            Text(step.title).font(.codeName).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: 260, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                .help("\(step.title)\n\(step.location.path):\(step.location.displayLine)")
            if let arrival {
                Text(arrival).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 200, alignment: .leading).fixedSize(horizontal: true, vertical: false)
            }
            if !step.verified {
                Label("unverified location", systemImage: "questionmark.circle").foregroundStyle(Tint.caution).fixedSize()
                    .help("Claude's location could not be matched to a symbol")
            }
            TextField("Note for this step…", text: Binding(get: { step.note }, set: { v in ws.traces.updateStep(step.id) { $0.note = v } }), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.callout)
                .lineLimit(1...4)
                .focused($focused)
                .onSubmit { stopEditing() }
                .onKeyPress(.escape) { stopEditing(); return .handled }
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Color(nsColor: .textBackgroundColor).opacity(focused ? 1 : 0.5), in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.box, style: .continuous)
                    .strokeBorder(focused ? Tint.path : Color.secondary.opacity(0.3), lineWidth: focused ? 1.5 : 1))
                .frame(maxWidth: .infinity)
        }
        .onChange(of: ws.editingStepID, initial: true) {
            if ws.editingStepID == step.id { focused = true }
        }
        .onChange(of: focused) {
            if focused { ws.editingStepID = step.id } else if ws.editingStepID == step.id { ws.editingStepID = nil }
        }
    }

    /// Leaves the note and hands the keyboard back to the code view.
    private func stopEditing() {
        ws.editingStepID = nil
        focused = false
        if let w = NSApp.keyWindow { PaneFocus.focusCodeView(w) }
    }
}

extension Workspace {
    /// Goes to a step of the active path and puts the cursor in its note field.
    func editStepNote(_ index: Int) {
        guard let step = traces.active?.steps[safe: index] else { return }
        playStep(index)
        editingStepID = step.id
    }
}
