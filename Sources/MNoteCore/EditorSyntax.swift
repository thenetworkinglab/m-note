// M-Note — Markdown engine.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

/// Finds what to colour in Markdown source. The Mac and iOS editors turn the styles into
/// their own fonts and colours.
public final class EditorSyntax {
    public enum Style {
        case quote, strong, emphasis, strikethrough, html, link, linkTarget, url, footnote, definition
        case code, marker, rule, heading
        /// A fenced block replaces any styles inside it; its fence lines are then dimmed.
        case codeBlock, fence
    }

    public init() {}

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

    private static let order: [(NSRegularExpression, Style)] = [
        (quote, .quote), (strong, .strong), (em, .emphasis), (strike, .strikethrough), (html, .html),
        (link, .link), (linkTarget, .linkTarget), (url, .url), (footRef, .footnote), (refDef, .definition),
        (inlineCode, .code), (listMarker, .marker), (taskBox, .marker), (rule, .rule),
        (heading, .heading), (setext, .heading),
    ]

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

    /// The range to restyle, and the styles to apply over the base text, in order. In a long
    /// document only the edited paragraph is scanned, unless a code fence came or went.
    public func scan(_ text: String, edited: NSRange?) -> (range: NSRange, styles: [(NSRange, Style)])? {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard full.length > 0 else { return nil }
        let fences = fenceRegions(ns)

        var range = full
        if let e = edited, ns.length > 30_000, fences.count == fenceCount {
            let start = min(e.location, ns.length)
            range = ns.paragraphRange(for: NSRange(location: start, length: min(e.length, ns.length - start)))
        }
        fenceCount = fences.count

        var styles: [(NSRange, Style)] = []
        for (re, style) in Self.order {
            re.enumerateMatches(in: text, range: range) { m, _, _ in
                if let r = m?.range, r.location != NSNotFound { styles.append((r, style)) }
            }
        }
        for f in fences {
            let overlap = NSIntersectionRange(f, range)
            guard overlap.length > 0 || NSLocationInRange(range.location, f) else { continue }
            styles.append((overlap.length > 0 ? overlap : f, .codeBlock))
            let first = ns.lineRange(for: NSRange(location: f.location, length: 0))
            styles.append((NSIntersectionRange(first, full), .fence))
            if NSMaxRange(f) > 0 {
                let last = ns.lineRange(for: NSRange(location: max(f.location, NSMaxRange(f) - 1), length: 0))
                if last.location != first.location { styles.append((last, .fence)) }
            }
        }
        return (range, styles)
    }
}
