// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import AppKit
import MNoteCore

/// Markdown syntax colouring for the source editor; EditorSyntax decides what gets which style.
@MainActor
final class EditorHighlighter {
    private(set) var font: NSFont
    private var bold: NSFont
    private var italic: NSFont
    private var boldItalic: NSFont
    /// Code spans and fenced blocks stay monospaced even with a proportional editor font.
    private var codeFont: NSFont

    init(font base: NSFont) {
        font = base
        bold = base; italic = base; boldItalic = base; codeFont = base
        setFont(base)
    }

    func setFont(_ base: NSFont) {
        let fm = NSFontManager.shared
        let size = base.pointSize
        font = base
        // The built-in SF Mono is a hidden system face; ask for its bold directly.
        bold = base.fontName.hasPrefix(".")
            ? .monospacedSystemFont(ofSize: size, weight: .bold)
            : fm.convert(base, toHaveTrait: .boldFontMask)
        italic = fm.convert(base, toHaveTrait: .italicFontMask)
        boldItalic = fm.convert(bold, toHaveTrait: .italicFontMask)
        codeFont = base.isFixedPitch ? base : .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: NSColor.textColor]
    }

    private let syntax = EditorSyntax()

    func highlight(_ ts: NSTextStorage, edited: NSRange?) {
        guard let (range, styles) = syntax.scan(ts.string, edited: edited) else { return }
        ts.setAttributes(baseAttributes, range: range)
        for (r, style) in styles {
            if style == .codeBlock {
                ts.setAttributes([.font: codeFont, .foregroundColor: NSColor.systemPink], range: r)
            } else {
                ts.addAttributes(attributes(style), range: r)
            }
        }
    }

    private func attributes(_ style: EditorSyntax.Style) -> [NSAttributedString.Key: Any] {
        switch style {
        case .strong: [.font: bold]
        case .emphasis: [.font: italic]
        case .strikethrough: [.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: NSColor.secondaryLabelColor]
        case .html: [.foregroundColor: NSColor.systemGray]
        case .link, .url: [.foregroundColor: NSColor.linkColor]
        case .footnote: [.foregroundColor: NSColor.systemPurple]
        case .code, .codeBlock: [.foregroundColor: NSColor.systemPink, .font: codeFont]
        case .marker: [.foregroundColor: NSColor.systemOrange, .font: bold]
        case .heading: [.foregroundColor: NSColor.systemBlue, .font: bold]
        case .quote, .linkTarget, .definition, .rule, .fence: [.foregroundColor: NSColor.secondaryLabelColor]
        }
    }
}
