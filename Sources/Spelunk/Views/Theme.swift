import AppKit
import SwiftUI

enum Theme {
    static func dynamic(_ light: NSColor, _ dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }

    static func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: a)
    }

    static let text = dynamic(hex(0x1f2328), hex(0xd4d4d8))
    static let background = dynamic(hex(0xfbfbfa), hex(0x1c1c1f))
    static let gutter = dynamic(hex(0xf2f2f0), hex(0x232327))
    static let gutterText = dynamic(hex(0x9a9a9a), hex(0x6b6b72))
    static let currentLine = dynamic(hex(0x0969da, 0.07), hex(0x58a6ff, 0.09))
    static let target = dynamic(hex(0xffd33d, 0.35), hex(0xbb8009, 0.35))
    static let occurrence = dynamic(hex(0x0969da, 0.13), hex(0x58a6ff, 0.2))
    static let added = dynamic(hex(0x1a7f37, 0.12), hex(0x2ea043, 0.18))
    static let removed = dynamic(hex(0xcf222e, 0.11), hex(0xf85149, 0.17))
    static let addedEmphasis = dynamic(hex(0x1a7f37, 0.28), hex(0x2ea043, 0.40))
    static let removedEmphasis = dynamic(hex(0xcf222e, 0.25), hex(0xf85149, 0.40))
    static let addedMarker = dynamic(hex(0x1a7f37), hex(0x3fb950))
    static let removedMarker = dynamic(hex(0xcf222e), hex(0xf85149))
    static let modifiedMarker = dynamic(hex(0x0969da), hex(0x58a6ff))
    static let traceLine = dynamic(hex(0x8250df, 0.10), hex(0xa371f7, 0.16))
    static let testRegion = dynamic(hex(0x000000, 0.025), hex(0xffffff, 0.025))

    /// Chrome colors by meaning. Each reads as text on a window or sidebar background in both
    /// appearances, and shares its hue with the editor's diff and syntax colors.
    static let positive = addedMarker
    static let negative = removedMarker
    static let info = modifiedMarker
    static let caution = dynamic(hex(0xa85400), hex(0xf0943c))
    static let violet = dynamic(hex(0x8250df), hex(0xa371f7))
    static let changeID = dynamic(hex(0xbf3989), hex(0xdb61a2))

    /// One color object per kind, so adjacent tokens of a kind share attributes and merge into one run.
    private static let tokenColors = Dictionary(uniqueKeysWithValues: TokenKind.allCases.map { ($0, makeColor($0)) })

    static func color(_ k: TokenKind) -> NSColor { tokenColors[k] ?? text }

    private static func makeColor(_ k: TokenKind) -> NSColor {
        switch k {
        case .keyword: dynamic(hex(0xcf222e), hex(0xff7b72))
        case .selfKeyword: dynamic(hex(0xcf222e), hex(0xff7b72))
        case .type: dynamic(hex(0x0a7d8c), hex(0x4ec9b0))
        case .function: dynamic(hex(0x0550ae), hex(0x79c0ff))
        case .macro: dynamic(hex(0x8250df), hex(0xd2a8ff))
        case .string: dynamic(hex(0x0a3069), hex(0xa5d6ff))
        case .number, .constant: dynamic(hex(0xbc4c00), hex(0xffa657))
        case .comment: dynamic(hex(0x6e7781), hex(0x8b949e))
        case .docComment: dynamic(hex(0x57606a), hex(0x9ea7b3))
        case .attribute: dynamic(hex(0x953800), hex(0xe3b341))
        case .lifetime: dynamic(hex(0xbc4c00), hex(0xffa657))
        case .field: dynamic(hex(0x6639ba), hex(0xc7a3ff))
        case .module: dynamic(hex(0x57606a), hex(0xb0b0b8))
        case .operatorToken, .plain: text
        }
    }

    static var codeFont: NSFont {
        let size = CGFloat(Prefs.fontSize.nonZero ?? 13)
        return NSFont(name: "SF Mono", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }
}

extension Double { var nonZero: Double? { self == 0 ? nil : self } }

/// SwiftUI colors by meaning, for everything outside the code text.
enum Tint {
    /// Done, passing, added, viewed.
    static let positive = Color(nsColor: Theme.positive)
    /// Errors, failures, removals.
    static let negative = Color(nsColor: Theme.negative)
    /// Warnings, pending states and answers from a weaker source.
    static let caution = Color(nsColor: Theme.caution)
    /// Neutral facts that still want a color: kinds, remotes, drafts.
    static let info = Color(nsColor: Theme.info)
    /// Anything Claude produced or is doing.
    static let claude = Color(nsColor: Theme.violet)
    /// Code paths and their steps.
    static let path = Color(nsColor: Theme.violet)
    /// A merged pull request.
    static let merged = Color(nsColor: Theme.violet)
    /// jj change ids.
    static let changeID = Color(nsColor: Theme.changeID)
}

extension ChangeTier {
    var color: Color {
        switch self {
        case .critical: Tint.negative
        case .behavior: Tint.caution
        case .supporting: Tint.info
        case .docs: .indigo
        case .tests: .teal
        case .mechanical: .gray
        }
    }
}

extension IntelSource {
    var color: Color {
        switch self {
        case .rustAnalyzer, .sourceKit, .leanServer: Tint.positive
        case .scip: Tint.info
        case .treeSitter, .textSearch: Tint.caution
        case .claude: Tint.claude
        case .manual: .secondary
        }
    }
}
