// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import AppKit

/// Lightweight Markdown syntax colouring for the source editor.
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

    private static func rx(_ p: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: [.anchorsMatchLines])
    }

    private static let heading = rx(#"^ {0,3}#{1,6}(?:[ \t].*)?$"#)
    private static let setext = rx(#"^.+\n {0,3}(?:=+|-+)[ \t]*$"#)
    private static let quote = rx(#"^ {0,3}>.*$"#)
    private static let listMarker = rx(#"^[ \t]*(?:>[ \t]?)*(?:[-+*]|\d{1,9}[.)])(?=[ \t])"#)
    private static let taskBox = rx(#"(?<=[-+*] |[.)] )\[[ xX]\]"#)
    private static let rule = rx(#"^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$"#)
    private static let strong = rx(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    private static let em = rx(#"(?<![*\w\\])(\*|_)(?=[^\s*_])(.+?)(?<=[^\s*_\\])\1(?![*\w])"#)
    private static let strike = rx(#"~~(?=\S).+?(?<=\S)~~"#)
    private static let inlineCode = rx(#"(`+)(?!`).+?(?<!`)\1(?!`)"#)
    private static let link = rx(#"!?\[[^\]\n]*\](?:\([^)\n]*\)|\[[^\]\n]*\])"#)
    private static let linkTarget = rx(#"(?<=\])(?:\([^)\n]*\)|\[[^\]\n]*\])"#)
    private static let url = rx(#"<[a-zA-Z][a-zA-Z0-9+.-]*:[^>\s]+>|\bhttps?://[^\s<>()]+"#)
    private static let html = rx(#"</?[A-Za-z][^>\n]*>|<!--.*?-->"#)
    private static let refDef = rx(#"^ {0,3}\[[^\]\n]+\]:.*$"#)
    private static let footRef = rx(#"\[\^[^\]\n]+\]"#)

    private var fenceCount = -1

    /// Ranges of fenced code blocks (including the fence lines).
    private func fenceRegions(_ ns: NSString) -> [NSRange] {
        var regions: [NSRange] = []
        var openStart: Int? = nil
        var openChar: unichar = 0
        var openLen = 0
        var loc = 0
        let len = ns.length
        while loc < len {
            let lr = ns.lineRange(for: NSRange(location: loc, length: 0))
            // count leading spaces
            var k = lr.location
            var spaces = 0
            while k < NSMaxRange(lr), ns.character(at: k) == 32, spaces < 4 { k += 1; spaces += 1 }
            if spaces < 4, k < NSMaxRange(lr) {
                let ch = ns.character(at: k)
                if ch == 96 || ch == 126 { // ` or ~
                    var run = 0
                    var m = k
                    while m < NSMaxRange(lr), ns.character(at: m) == ch { run += 1; m += 1 }
                    if run >= 3 {
                        if let s = openStart {
                            if ch == openChar && run >= openLen {
                                regions.append(NSRange(location: s, length: NSMaxRange(lr) - s))
                                openStart = nil
                            }
                        } else {
                            openStart = lr.location; openChar = ch; openLen = run
                        }
                    }
                }
            }
            loc = NSMaxRange(lr)
            if lr.length == 0 { break }
        }
        if let s = openStart { regions.append(NSRange(location: s, length: len - s)) }
        return regions
    }

    func highlight(_ ts: NSTextStorage, edited: NSRange?) {
        let ns = ts.string as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard full.length > 0 else { return }
        let fences = fenceRegions(ns)

        var range = full
        if let e = edited, ns.length > 30_000, fences.count == fenceCount {
            range = ns.paragraphRange(for: NSRange(location: min(e.location, ns.length), length: min(e.length, ns.length - min(e.location, ns.length))))
        }
        fenceCount = fences.count

        ts.setAttributes(baseAttributes, range: range)

        func apply(_ re: NSRegularExpression, _ attrs: [NSAttributedString.Key: Any], group: Int = 0) {
            re.enumerateMatches(in: ts.string, range: range) { m, _, _ in
                guard let r = m?.range(at: group), r.location != NSNotFound else { return }
                ts.addAttributes(attrs, range: r)
            }
        }

        let headingColor = NSColor.systemBlue
        let markerColor = NSColor.systemOrange
        let codeColor = NSColor.systemPink
        let dim = NSColor.secondaryLabelColor

        apply(Self.quote, [.foregroundColor: dim])
        apply(Self.strong, [.font: bold])
        apply(Self.em, [.font: italic])
        apply(Self.strike, [.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: dim])
        apply(Self.html, [.foregroundColor: NSColor.systemGray])
        apply(Self.link, [.foregroundColor: NSColor.linkColor])
        apply(Self.linkTarget, [.foregroundColor: dim])
        apply(Self.url, [.foregroundColor: NSColor.linkColor])
        apply(Self.footRef, [.foregroundColor: NSColor.systemPurple])
        apply(Self.refDef, [.foregroundColor: dim])
        apply(Self.inlineCode, [.foregroundColor: codeColor, .font: codeFont])
        apply(Self.listMarker, [.foregroundColor: markerColor, .font: bold])
        apply(Self.taskBox, [.foregroundColor: markerColor, .font: bold])
        apply(Self.rule, [.foregroundColor: dim])
        apply(Self.heading, [.foregroundColor: headingColor, .font: bold])
        apply(Self.setext, [.foregroundColor: headingColor, .font: bold])

        for f in fences where NSIntersectionRange(f, range).length > 0 || NSLocationInRange(range.location, f) {
            let r = NSIntersectionRange(f, range).length > 0 ? NSIntersectionRange(f, range) : f
            ts.setAttributes([.font: codeFont, .foregroundColor: codeColor], range: r)
            // dim the fence lines themselves
            let first = ns.lineRange(for: NSRange(location: f.location, length: 0))
            ts.addAttribute(.foregroundColor, value: dim, range: NSIntersectionRange(first, full))
            if NSMaxRange(f) > 0 {
                let last = ns.lineRange(for: NSRange(location: max(f.location, NSMaxRange(f) - 1), length: 0))
                if last.location != first.location {
                    ts.addAttribute(.foregroundColor, value: dim, range: last)
                }
            }
        }
    }
}
