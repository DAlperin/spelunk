import SwiftUI

/// Compact picker for the model and effort of one or more Claude features. With several features
/// the menu has a section for each, and the label names each feature's model when they differ.
struct ModelMenu: View {
    let tasks: [ClaudeTask]
    /// Bumped when a setting changes, here or in Settings, so the label reads the new values.
    @State private var revision = 0

    init(task: ClaudeTask) { tasks = [task] }
    init(tasks: [ClaudeTask]) { self.tasks = tasks }

    private func model(_ t: ClaudeTask) -> String { Claude.model(for: t) }
    private func effort(_ t: ClaudeTask) -> String { UserDefaults.standard.string(forKey: t.effortKey) ?? "" }
    private func set(_ value: String, _ key: String) { UserDefaults.standard.set(value, forKey: key); revision += 1 }

    private func summary(_ t: ClaudeTask) -> String {
        ClaudeModels.label(model(t)) + (effort(t).isEmpty ? "" : " · \(effort(t))")
    }

    private var label: String {
        let summaries = tasks.map(summary)
        if Set(summaries).count <= 1 { return summaries.first ?? "" }
        return zip(tasks, summaries).map { "\($0.label) \($1)" }.joined(separator: ", ")
    }

    var body: some View {
        let _ = revision
        Menu {
            ForEach(tasks) { t in
                Section(tasks.count > 1 ? t.label : "Model for \(t.label.lowercased())") {
                    ForEach(ClaudeModels.aliases, id: \.id) { m in
                        Button { set(m.id, t.modelKey) } label: {
                            if model(t) == m.id { Label(m.label, systemImage: "checkmark") } else { Text(m.label) }
                        }
                    }
                    Menu("Effort: \(effort(t).isEmpty ? "default" : effort(t))") {
                        Button { set("", t.effortKey) } label: { effort(t).isEmpty ? Label("Default", systemImage: "checkmark") : Label("Default", systemImage: "") }
                        ForEach(ClaudeModels.efforts, id: \.self) { e in
                            Button { set(e, t.effortKey) } label: {
                                if effort(t) == e { Label(e, systemImage: "checkmark") } else { Text(e) }
                            }
                        }
                    }
                }
            }
        } label: {
            Text(label).font(.caption)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Claude model and effort for " + tasks.map { $0.label.lowercased() }.joined(separator: " and "))
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in revision += 1 }
    }
}

/// Per-task model settings, including full model names.
struct ClaudeSettingsSection: View {
    var body: some View {
        Section("Claude models") {
            ForEach(ClaudeTask.allCases) { t in ClaudeTaskRow(task: t) }
            Text("Aliases (fable, opus, sonnet, haiku) resolve to the latest model in each family. Full model names such as claude-opus-5-5 also work.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ClaudeTaskRow: View {
    let task: ClaudeTask
    @AppStorage private var model: String
    @AppStorage private var effort: String

    init(task: ClaudeTask) {
        self.task = task
        _model = AppStorage(wrappedValue: "", task.modelKey)
        _effort = AppStorage(wrappedValue: "", task.effortKey)
    }

    var body: some View {
        HStack {
            Text(task.label).frame(width: 110, alignment: .leading)
            TextField("model", text: $model, prompt: Text(task.defaultModel))
                .frame(width: 150)
            Menu("Presets") {
                ForEach(ClaudeModels.aliases, id: \.id) { m in Button(m.label) { model = m.id } }
            }.fixedSize()
            Picker("", selection: $effort) {
                Text("default effort").tag("")
                ForEach(ClaudeModels.efforts, id: \.self) { Text($0).tag($0) }
            }.labelsHidden().frame(width: 130)
        }
    }
}
