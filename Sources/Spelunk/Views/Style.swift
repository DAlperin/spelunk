import SwiftUI

/// The type scale for text that is not a system text style: code shown outside the editor, and the
/// small labels on tags, key caps and glyphs.
extension Font {
    /// Code in lists and panes.
    static let code = Font.system(size: 11, design: .monospaced)
    /// A symbol name that heads a row.
    static let codeName = Font.system(size: 12, weight: .medium, design: .monospaced)
    /// Locations, ids and line numbers beside code.
    static let codeCaption = Font.system(size: 10, design: .monospaced)
    /// Tag labels.
    static let tag = Font.system(size: 10, weight: .medium)
    /// Tag labels that are code: kinds, roles, modes.
    static let tagMono = Font.system(size: 10, weight: .semibold, design: .monospaced)
    /// Disclosure chevrons and tier glyphs.
    static let glyph = Font.system(size: 8, weight: .semibold)
}

/// Corner radii, from the smallest element to the largest.
enum Radius {
    static let tag: CGFloat = 4
    static let box: CGFloat = 6
    static let card: CGFloat = 8
    static let panel: CGFloat = 12
}

/// A small tinted label: where an answer came from, a state, a kind.
struct Tag: View {
    let text: String
    var tint: Color = .secondary
    var mono = false
    /// A fixed width lines tags up in a column.
    var width: CGFloat?

    init(_ text: String, tint: Color = .secondary, mono: Bool = false, width: CGFloat? = nil) {
        self.text = text
        self.tint = tint
        self.mono = mono
        self.width = width
    }

    var body: some View {
        Text(text).font(mono ? .tagMono : .tag).lineLimit(1)
            .frame(width: width)
            .padding(.horizontal, width == nil ? 5 : 0).padding(.vertical, 1)
            .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: Radius.tag, style: .continuous))
            .foregroundStyle(tint)
    }
}

/// A keyboard-key glyph, small beside labels or regular in body text.
struct KeyCap: View {
    let key: String
    var regular = false

    init(_ key: String, regular: Bool = false) {
        self.key = key
        self.regular = regular
    }

    var body: some View {
        Text(key).font(.system(size: regular ? 12 : 10, weight: .medium, design: .rounded))
            .padding(.horizontal, regular ? 6 : 4).padding(.vertical, regular ? 2 : 1)
            .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: Radius.tag, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.tag, style: .continuous).strokeBorder(Color.secondary.opacity(0.22)))
            .foregroundStyle(.secondary)
    }
}

/// A sentence that stands in for a pane's content while there is none.
struct PaneHint: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
    }
}

extension View {
    /// A tinted box for a notice inside a pane or sidebar.
    func noticeBox(_ tint: Color, padding: CGFloat = 8) -> some View {
        self.padding(padding)
            .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
    }

    /// An inset box for a signature or a few lines of code.
    func codeBox(padding: CGFloat = 6) -> some View {
        self.padding(padding)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
    }

    /// The material, border and shadow of a panel that floats over the editor.
    func floatingPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
        return self.background(.regularMaterial, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.secondary.opacity(0.25)))
            .shadow(color: .black.opacity(0.22), radius: 20, y: 8)
    }

    /// The highlight of the keyboard-selected row in a floating list.
    func selectedRow(_ selected: Bool) -> some View {
        self.background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: Radius.box, style: .continuous))
            .padding(.horizontal, 6)
    }
}
