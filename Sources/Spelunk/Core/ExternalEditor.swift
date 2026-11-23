import AppKit
import Foundation

/// Presets for handing the current file and line off to an external editor.
enum ExternalEditorPreset: String, CaseIterable, Identifiable, Sendable {
    case auto
    case zed
    case cursor
    case vscode
    case xcode
    case sublime
    case system
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: "Automatic (detect installed editor)"
        case .zed: "Zed"
        case .cursor: "Cursor"
        case .vscode: "Visual Studio Code"
        case .xcode: "Xcode"
        case .sublime: "Sublime Text"
        case .system: "macOS Default App"
        case .custom: "Custom Command…"
        }
    }

    /// CLI candidates in priority order.
    var candidates: [String] {
        switch self {
        case .zed:
            return [
                Shell.which("zed"),
                "/usr/local/bin/zed",
                "/opt/homebrew/bin/zed",
                "/Applications/Zed.app/Contents/MacOS/cli",
            ].compactMap { $0 }
        case .cursor:
            return [
                Shell.which("cursor"),
                "/usr/local/bin/cursor",
                "/opt/homebrew/bin/cursor",
                "/Applications/Cursor.app/Contents/Resources/app/bin/cursor",
            ].compactMap { $0 }
        case .vscode:
            return [
                Shell.which("code"),
                "/usr/local/bin/code",
                "/opt/homebrew/bin/code",
                "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code",
            ].compactMap { $0 }
        case .xcode:
            return [Shell.which("xed"), "/usr/bin/xed"].compactMap { $0 }
        case .sublime:
            return [
                Shell.which("subl"),
                "/usr/local/bin/subl",
                "/opt/homebrew/bin/subl",
                "/Applications/Sublime Text.app/Contents/SharedSupport/bin/subl",
            ].compactMap { $0 }
        default:
            return []
        }
    }

    func locateBinary() -> String? {
        let fm = FileManager.default
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    func arguments(path: String, line: Int, col: Int) -> [String] {
        switch self {
        case .zed, .sublime: ["\(path):\(line):\(col)"]
        case .cursor, .vscode: ["-g", "\(path):\(line):\(col)"]
        case .xcode: ["-l", "\(line)", path]
        default: [path]
        }
    }
}

enum ExternalEditor {
    /// Order tried by `.auto`.
    static let detectOrder: [ExternalEditorPreset] = [.zed, .cursor, .vscode, .xcode, .sublime]

    static func detectedPreset() -> ExternalEditorPreset? {
        detectOrder.first { $0.locateBinary() != nil }
    }

    /// Substitutes `{path}`, `{line}`, and `{col}` into a custom command template, returning shell-safe
    /// arguments tokenized by whitespace and quotes.
    static func expandCustomCommand(_ template: String, path: String, line: Int, col: Int) -> [String] {
        let tokens = splitCommand(template)
        guard !tokens.isEmpty else { return [] }
        return tokens.map { tok in
            tok.replacingOccurrences(of: "{path}", with: path)
                .replacingOccurrences(of: "{line}", with: String(line))
                .replacingOccurrences(of: "{col}", with: String(col))
        }
    }

    /// Splits a shell-like command line respecting single and double quotes and backslash escapes.
    static func splitCommand(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var quote: Character?
        var escaped = false
        for ch in s {
            if escaped {
                cur.append(ch)
                escaped = false
                continue
            }
            if ch == "\\", quote != "'" {
                escaped = true
                continue
            }
            if let q = quote {
                if ch == q { quote = nil } else { cur.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch.isWhitespace {
                if !cur.isEmpty { out.append(cur); cur = "" }
            } else {
                cur.append(ch)
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// Opens `url` at 1-based `line` and `col` using the configured editor.
    /// Returns a human-readable status/error message if something noteworthy happened.
    @MainActor
    static func open(url: URL, line: Int, col: Int, cwd: URL) async -> String? {
        let preset = ExternalEditorPreset(rawValue: Prefs.externalEditor) ?? .auto
        let path = url.path
        let l = max(1, line), c = max(1, col)

        switch preset {
        case .system:
            NSWorkspace.shared.open(url)
            return nil
        case .custom:
            let tpl = Prefs.externalEditorCustom.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tpl.isEmpty else {
                NSWorkspace.shared.open(url)
                return "No custom editor command set in Settings; opened with macOS default"
            }
            let argv = expandCustomCommand(tpl, path: path, line: l, col: c)
            guard let exe = argv.first else { return "Invalid custom editor command" }
            let bin = exe.contains("/") ? exe : (Shell.which(exe) ?? exe)
            return launch(executable: bin, args: Array(argv.dropFirst()), cwd: cwd, name: exe)
        case .auto:
            if let found = detectedPreset(), let bin = found.locateBinary() {
                return launch(executable: bin, args: found.arguments(path: path, line: l, col: c), cwd: cwd, name: found.label)
            }
            NSWorkspace.shared.open(url)
            return nil
        case .zed, .cursor, .vscode, .xcode, .sublime:
            guard let bin = preset.locateBinary() else {
                NSWorkspace.shared.open(url)
                return "\(preset.label) CLI not found; opened with macOS default"
            }
            return launch(executable: bin, args: preset.arguments(path: path, line: l, col: c), cwd: cwd, name: preset.label)
        }
    }

    private static func launch(executable: String, args: [String], cwd: URL, name: String) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = args
        p.currentDirectoryURL = cwd
        p.environment = Shell.environment
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            return nil
        } catch {
            return "Could not launch \(name): \(error.localizedDescription)"
        }
    }
}
