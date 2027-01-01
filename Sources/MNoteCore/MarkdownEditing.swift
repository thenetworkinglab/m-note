// M-Note — Markdown engine.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

/// A change to make to the source, and what to select afterwards. Ranges are UTF-16,
/// as used by the text views; `selection` is in the changed text.
public struct TextEdit: Equatable {
    public var range: NSRange
    public var replacement: String
    public var selection: NSRange

    public init(range: NSRange, replacement: String, selection: NSRange) {
        self.range = range
        self.replacement = replacement
        self.selection = selection
    }
}

/// The editor's Markdown commands, as plain functions shared by the Mac and iOS editors.
public enum MarkdownEditing {
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }

    /// Bold, italic and so on: wraps the selection, or unwraps it if it is already wrapped.
    public static func wrap(_ text: String, selection sel: NSRange, prefix: String, suffix: String, placeholder: String) -> TextEdit {
        let ns = text as NSString
        let selected = ns.substring(with: sel)
        let p = (prefix as NSString).length, s = (suffix as NSString).length
        if sel.location >= p, NSMaxRange(sel) + s <= ns.length,
           ns.substring(with: NSRange(location: sel.location - p, length: p)) == prefix,
           ns.substring(with: NSRange(location: NSMaxRange(sel), length: s)) == suffix {
            let outer = NSRange(location: sel.location - p, length: sel.length + p + s)
            return TextEdit(range: outer, replacement: selected,
                            selection: NSRange(location: outer.location, length: sel.length))
        }
        let inner = selected.isEmpty ? placeholder : selected
        return TextEdit(range: sel, replacement: prefix + inner + suffix,
                        selection: NSRange(location: sel.location + p, length: (inner as NSString).length))
    }

    /// Makes the selection a link, leaving the part still to be filled in selected.
    public static func link(_ text: String, selection sel: NSRange) -> TextEdit {
        let selected = (text as NSString).substring(with: sel)
        if selected.hasPrefix("http://") || selected.hasPrefix("https://") {
            return TextEdit(range: sel, replacement: "[link text](\(selected))",
                            selection: NSRange(location: sel.location + 1, length: 9))
        }
        let label = selected.isEmpty ? "link text" : selected
        return TextEdit(range: sel, replacement: "[\(label)](https://)",
                        selection: NSRange(location: sel.location + (label as NSString).length + 3, length: 8))
    }

    private static let linePrefix = rx(#"^(#{1,6}\s+|>\s?|[-*+]\s+\[[ xX]\]\s+|[-*+]\s+)"#)

    /// Sets (or toggles off) a heading level, quote or list prefix on the selected lines.
    public static func setLinePrefix(_ text: String, selection: NSRange, prefix: String) -> TextEdit {
        let ns = text as NSString
        let lr = ns.lineRange(for: selection)
        let block = ns.substring(with: lr)
        var lines = block.components(separatedBy: "\n")
        let trailingNewline = block.hasSuffix("\n")
        if trailingNewline { lines.removeLast() }
        let allHave = lines.allSatisfy { $0.hasPrefix(prefix) || $0.isEmpty }
        let out = lines.map { line -> String in
            if line.isEmpty { return line }
            if allHave { return String(line.dropFirst(prefix.count)) }
            let r = NSRange(location: 0, length: (line as NSString).length)
            return prefix + linePrefix.stringByReplacingMatches(in: line, range: r, withTemplate: "")
        }.joined(separator: "\n") + (trailingNewline ? "\n" : "")
        return TextEdit(range: lr, replacement: out,
                        selection: NSRange(location: lr.location, length: (out as NSString).length - (trailingNewline ? 1 : 0)))
    }

    private static let listItem = rx(#"^(\s*(?:>\s?)*)(?:([-+*])|(\d{1,9})([.)]))(\s+)(\[[ xX]\]\s+)?(.*)$"#)
    private static let quoteLine = rx(#"^(\s*(?:>\s?)+)(.*)$"#)

    /// What Return should do inside a list or quote: carry it on, or end it on an empty item.
    /// Nil means an ordinary new line.
    public static func newline(_ text: String, selection sel: NSRange) -> TextEdit? {
        guard sel.length == 0 else { return nil }
        let ns = text as NSString
        let lr = ns.lineRange(for: NSRange(location: sel.location, length: 0))
        var line = ns.substring(with: lr)
        if line.hasSuffix("\n") { line.removeLast() }
        let lns = line as NSString
        let whole = NSRange(location: 0, length: lns.length)

        func insert(_ s: String) -> TextEdit {
            TextEdit(range: sel, replacement: s, selection: NSRange(location: sel.location + (s as NSString).length, length: 0))
        }
        func replaceLine(with s: String) -> TextEdit {
            TextEdit(range: NSRange(location: lr.location, length: lns.length), replacement: s,
                     selection: NSRange(location: lr.location + (s as NSString).length, length: 0))
        }

        if let m = listItem.firstMatch(in: line, range: whole) {
            func g(_ i: Int) -> String? {
                let r = m.range(at: i)
                return r.location == NSNotFound ? nil : lns.substring(with: r)
            }
            guard sel.location >= lr.location + m.range(at: 7).location else { return nil }
            let indent = g(1) ?? ""
            if (g(7) ?? "").trimmingCharacters(in: .whitespaces).isEmpty, sel.location == lr.location + lns.length {
                return replaceLine(with: indent)
            }
            var marker = g(2) ?? ""
            if let num = g(3), let n = Int(num) { marker = "\(n + 1)" + (g(4) ?? ".") }
            return insert("\n" + indent + marker + (g(5) ?? " ") + (g(6) != nil ? "[ ] " : ""))
        }
        if let m = quoteLine.firstMatch(in: line, range: whole) {
            if lns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces).isEmpty { return replaceLine(with: "") }
            guard sel.location >= lr.location + m.range(at: 2).location else { return nil }
            return insert("\n" + lns.substring(with: m.range(at: 1)))
        }
        return nil
    }

    private static let taskItem = rx(#"^\s*(?:>\s*)*(?:[-+*]|\d+[.)])\s+(\[[ xX]\])"#)

    /// Ticks or unticks the task on the line starting at `lineStart`; nil if it isn't a task.
    public static func toggleTask(_ text: String, lineStart: Int, selection: NSRange) -> TextEdit? {
        let ns = text as NSString
        guard lineStart >= 0, lineStart < ns.length else { return nil }
        let lr = ns.lineRange(for: NSRange(location: lineStart, length: 0))
        let line = ns.substring(with: lr)
        guard let m = taskItem.firstMatch(in: line, range: NSRange(location: 0, length: lr.length)) else { return nil }
        let mark = NSRange(location: lr.location + m.range(at: 1).location + 1, length: 1)
        return TextEdit(range: mark, replacement: ns.substring(with: mark) == " " ? "x" : " ", selection: selection)
    }

    /// UTF-16 offset of the start of every line.
    public static func lineStarts(_ text: String) -> [Int] {
        var starts = [0]
        var idx = 0
        for u in text.utf16 {
            idx += 1
            if u == 10 { starts.append(idx) }
        }
        return starts
    }
}
