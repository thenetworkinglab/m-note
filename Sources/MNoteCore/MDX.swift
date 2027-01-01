// M-Note — Markdown engine.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

/// MDX is Markdown mixed with JavaScript components. We don't run the JavaScript; this turns
/// the source into plain Markdown that shows the writing, keeping every line in its place so
/// that scrolling and headings still match the file.
enum MDX {
    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    /// Real statements only, so that prose starting with "import" or "export" stays.
    private static let statement = rx(#"^(?:import\s*(?:["'{*]|[\w$]+(?:\s*,.*)?\s+from\s)|export\s*(?:default\b|const\b|let\b|var\b|function\b|class\b|async\b|type\b|interface\b|\{|\*))"#)
    /// A component tag opening a line: capitalised, or a fragment.
    private static let tagStart = rx(#"^(?:</?[A-Z][\w.]*(?=[\s/>]|$)|</?>)"#)

    static func markdown(_ source: String) -> String {
        var lines = source.components(separatedBy: "\n")
        var i = 0

        // Settings at the top of the file, between --- lines: show them as code.
        if lines[0].trimmed == "---", let end = lines.dropFirst().firstIndex(where: { $0.trimmed == "---" }) {
            lines[0] = "```yaml"
            lines[end] = "```"
            i = end + 1
        }

        var fence: (char: Character, len: Int)?
        var indents: [Int?] = []     // for each open component, how far its content is indented
        var afterBlank = true
        while i < lines.count {
            // Content inside a component is often indented; that doesn't make it a code block.
            if !indents.isEmpty, !lines[i].trimmed.isEmpty {
                let spaces = lines[i].prefix { $0 == " " }.count
                if indents[indents.count - 1] == nil { indents[indents.count - 1] = spaces }
                lines[i].removeFirst(min(spaces, indents[indents.count - 1] ?? 0))
            }
            let line = lines[i], t = line.trimmed

            if let f = fence {
                if t.allSatisfy({ $0 == f.char }), t.count >= f.len { fence = nil }
                afterBlank = false
                i += 1
                continue
            }
            if let open = BlockParser.fenceOpen(t) {
                fence = (open.char, open.len)
                afterBlank = false
                i += 1
                continue
            }
            if afterBlank, matches(statement, line) {
                while i < lines.count, !lines[i].trimmed.isEmpty { lines[i] = ""; i += 1 }
                continue
            }
            if t.hasPrefix("{/*"), let end = lines[i...].firstIndex(where: { $0.contains("*/}") }), lines[end].trimmed.hasSuffix("*/}") {
                for k in i...end { lines[k] = "" }
                afterBlank = true
                i = end + 1
                continue
            }
            if matches(tagStart, t), let end = tagEnd(lines, from: i) {
                let whole = lines[i...end].map(\.trimmed).joined(separator: " ")
                for k in i...end { lines[k] = "" }
                if whole.hasPrefix("</") {
                    _ = indents.popLast()
                } else if whole.hasSuffix("/>") {
                    lines[i] = "`<" + whole.dropFirst().prefix { !$0.isWhitespace && $0 != "/" } + " />`"
                } else {
                    indents.append(nil)
                }
                afterBlank = true
                i = end + 1
                continue
            }
            afterBlank = t.isEmpty
            i += 1
        }
        return lines.joined(separator: "\n")
    }

    /// The line on which the tag starting at `start` closes, if nothing else follows it there.
    private static func tagEnd(_ lines: [String], from start: Int) -> Int? {
        var depth = 0
        var quote: Character?
        for i in start..<lines.count {
            let t = lines[i].trimmed
            if t.isEmpty { return nil }
            for (k, c) in t.enumerated() {
                if let q = quote {
                    if c == q { quote = nil }
                } else if c == "\"" || c == "'" || c == "`" {
                    quote = c
                } else if c == "{" {
                    depth += 1
                } else if c == "}" {
                    depth -= 1
                } else if c == ">", depth == 0 {
                    return k == t.count - 1 ? i : nil
                }
            }
        }
        return nil
    }
}
