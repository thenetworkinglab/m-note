// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

struct Line {
    var text: String
    var num: Int   // 0-based line number in the original source
}

enum Align { case none, left, center, right }

struct ListItem {
    var task: Bool?
    var line: Int
    var blocks: [Block]
}

indirect enum Block {
    case heading(level: Int, text: String, line: Int)
    case paragraph(text: String, line: Int)
    case code(lang: String, text: String, line: Int)
    case quote(blocks: [Block], line: Int)
    case list(ordered: Bool, start: Int, tight: Bool, items: [ListItem], line: Int)
    case rule(line: Int)
    case table(header: [String], align: [Align], rows: [[String]], line: Int)
    case html(String, line: Int)

    var line: Int {
        switch self {
        case .heading(_, _, let l), .paragraph(_, let l), .code(_, _, let l), .quote(_, let l),
             .list(_, _, _, _, let l), .rule(let l), .table(_, _, _, let l), .html(_, let l):
            return l
        }
    }
}

final class ParseContext {
    var refs: [String: (url: String, title: String?)] = [:]
    var footnoteDefs: [String: [Block]] = [:]

    static func normalizeLabel(_ s: String) -> String {
        s.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

struct ListMarker {
    var ordered: Bool
    var delim: Character
    var start: Int
    var contentIndent: Int
    var empty: Bool
}

struct BlockParser {
    let ctx: ParseContext

    // MARK: - Line classifiers

    static func fenceOpen(_ t: String) -> (char: Character, len: Int, info: String)? {
        guard let c = t.first, c == "`" || c == "~" else { return nil }
        let len = t.prefix(while: { $0 == c }).count
        guard len >= 3 else { return nil }
        let info = String(t.dropFirst(len)).trimmed
        if c == "`" && info.contains("`") { return nil }
        return (c, len, info)
    }

    private static let atxClose = Rx(#"(^|[ \t]+)#+[ \t]*$"#)

    static func atxHeading(_ t: String) -> (Int, String)? {
        let level = t.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(level) else { return nil }
        let rest = t.dropFirst(level)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        var content = String(rest).trimmed
        let ns = content as NSString
        if let m = atxClose.re.firstMatch(in: content, range: NSRange(location: 0, length: ns.length)) {
            content = ns.replacingCharacters(in: m.range, with: "")
        }
        return (level, content.trimmed)
    }

    static func isThematicBreak(_ t: String) -> Bool {
        let chars = t.filter { $0 != " " && $0 != "\t" }
        guard chars.count >= 3, let c = chars.first, c == "-" || c == "*" || c == "_" else { return false }
        return chars.allSatisfy { $0 == c }
    }

    static func listMarker(_ raw: String) -> ListMarker? {
        let ind = raw.leadingSpaceCount
        guard ind < 4 else { return nil }
        let chars = Array(raw.dropFirst(ind))
        guard let c0 = chars.first else { return nil }
        var markerLen = 0
        var ordered = false
        var delim: Character = c0
        var start = 1
        if c0 == "-" || c0 == "+" || c0 == "*" {
            markerLen = 1
        } else {
            var k = 0
            while k < chars.count && k < 9 && chars[k].isASCII && chars[k].isNumber { k += 1 }
            guard k > 0, k < chars.count, chars[k] == "." || chars[k] == ")" else { return nil }
            ordered = true
            delim = chars[k]
            start = Int(String(chars[0..<k])) ?? 1
            markerLen = k + 1
        }
        let rest = chars[markerLen...]
        if rest.allSatisfy({ $0 == " " || $0 == "\t" }) {
            return ListMarker(ordered: ordered, delim: delim, start: start, contentIndent: ind + markerLen + 1, empty: true)
        }
        guard rest.first == " " || rest.first == "\t" else { return nil }
        let spaces = rest.prefix(while: { $0 == " " }).count
        let ci = (spaces >= 5 || spaces == 0) ? ind + markerLen + 1 : ind + markerLen + spaces
        return ListMarker(ordered: ordered, delim: delim, start: start, contentIndent: ci, empty: false)
    }

    private static let blockTags: Set<String> = [
        "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption", "center", "col",
        "colgroup", "dd", "details", "dialog", "dir", "div", "dl", "dt", "fieldset", "figcaption", "figure",
        "footer", "form", "frame", "frameset", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hr",
        "html", "iframe", "legend", "li", "link", "main", "menu", "menuitem", "nav", "noframes", "ol",
        "optgroup", "option", "p", "param", "search", "section", "summary", "table", "tbody", "td", "tfoot",
        "th", "thead", "title", "tr", "track", "ul", "picture", "video", "audio", "source", "center",
    ]

    private static let completeTag = Rx(#"^(?:<[A-Za-z][A-Za-z0-9-]*(?:\s+[A-Za-z_:][A-Za-z0-9_.:-]*(?:\s*=\s*(?:[^\s"'=<>`]+|'[^']*'|"[^"]*"))?)*\s*/?>|</[A-Za-z][A-Za-z0-9-]*\s*>)\s*$"#)

    /// (end marker for types 1-5 or nil = ends at blank line, can interrupt paragraph)
    static func htmlBlockKind(_ t: String) -> (end: String?, canInterrupt: Bool)? {
        guard t.hasPrefix("<") else { return nil }
        let lower = t.lowercased()
        for tag in ["pre", "script", "style", "textarea"] {
            if lower.hasPrefix("<" + tag) {
                let after = lower.dropFirst(tag.count + 1).first
                if after == nil || after == " " || after == ">" || after == "\t" { return ("</" + tag + ">", true) }
            }
        }
        if t.hasPrefix("<!--") { return ("-->", true) }
        if t.hasPrefix("<?") { return ("?>", true) }
        if t.hasPrefix("<![CDATA[") { return ("]]>", true) }
        if t.hasPrefix("<!"), t.dropFirst(2).first?.isLetter == true { return (">", true) }
        // type 6
        var name = ""
        var rest = lower.dropFirst()
        if rest.first == "/" { rest = rest.dropFirst() }
        for ch in rest {
            if ch.isLetter || ch.isNumber || ch == "-" { name.append(ch) } else { break }
        }
        if !name.isEmpty, blockTags.contains(name) {
            let after = rest.dropFirst(name.count)
            if after.isEmpty || after.first == " " || after.first == "\t" || after.first == ">" || after.hasPrefix("/>") {
                return (nil, true)
            }
        }
        // type 7
        if completeTag.matches(t) { return (nil, false) }
        return nil
    }

    static func startsNewBlock(_ lt: String) -> Bool {
        let ind = lt.leadingSpaceCount
        guard ind < 4 else { return false }
        let s = String(lt.dropFirst(ind))
        if fenceOpen(s) != nil { return true }
        if atxHeading(s) != nil { return true }
        if isThematicBreak(s) { return true }
        if s.hasPrefix(">") { return true }
        if let m = listMarker(lt), !m.empty, !m.ordered || m.start == 1 { return true }
        if let k = htmlBlockKind(s), k.canInterrupt { return true }
        return false
    }

    // MARK: Tables

    static func splitRow(_ s: String) -> [String] {
        var t = s.trimmed
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") && !t.hasSuffix("\\|") { t.removeLast() }
        var cells: [String] = []
        var cur = ""
        var prevBackslash = false
        for ch in t {
            if ch == "|" {
                if prevBackslash {
                    cur.removeLast()
                    cur.append("|")
                } else {
                    cells.append(cur); cur = ""
                }
                prevBackslash = false
                continue
            }
            cur.append(ch)
            prevBackslash = (ch == "\\") && !prevBackslash
        }
        cells.append(cur)
        return cells.map { $0.trimmed }
    }

    static func delimiterRow(_ s: String) -> [Align]? {
        let t = s.trimmed
        guard t.contains("|") || t.contains(":") else { return nil }
        guard t.allSatisfy({ $0 == "|" || $0 == "-" || $0 == ":" || $0 == " " || $0 == "\t" }) else { return nil }
        let cells = splitRow(t)
        var out: [Align] = []
        for c in cells {
            guard !c.isEmpty else { return nil }
            let core = c.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard !core.isEmpty, core.allSatisfy({ $0 == "-" }) else { return nil }
            let l = c.hasPrefix(":"), r = c.hasSuffix(":")
            out.append(l && r ? .center : r ? .right : l ? .left : .none)
        }
        return out
    }

    static func tableAt(_ lines: [Line], _ i: Int) -> (header: [String], align: [Align])? {
        guard i + 1 < lines.count else { return nil }
        let h = lines[i].text, d = lines[i + 1].text
        guard h.contains("|"), h.leadingSpaceCount < 4, d.leadingSpaceCount < 4 else { return nil }
        guard let aligns = delimiterRow(d) else { return nil }
        let cells = splitRow(h)
        guard cells.count == aligns.count else { return nil }
        return (cells, aligns)
    }

    private static let refDef = Rx(#"^\[((?:[^\]\\]|\\.)+)\]:\s*(<[^>]*>|\S+)(?:\s+("[^"]*"|'[^']*'|\([^)]*\)))?\s*$"#)
    private static let footnoteDef = Rx(#"^\[\^([^\]]+)\]:[ \t]?(.*)$"#)

    // MARK: - Parse

    func parse(_ lines: [Line]) -> [Block] {
        var blocks: [Block] = []
        var i = 0
        let n = lines.count

        while i < n {
            let raw = lines[i].text
            let num = lines[i].num
            if raw.isBlankLine { i += 1; continue }
            let indent = raw.leadingSpaceCount

            // Indented code
            if indent >= 4 {
                var code: [String] = []
                var j = i
                while j < n {
                    let t = lines[j].text
                    if t.isBlankLine {
                        code.append(String(t.dropFirst(min(4, t.count)))); j += 1
                    } else if t.leadingSpaceCount >= 4 {
                        code.append(String(t.dropFirst(4))); j += 1
                    } else { break }
                }
                while let last = code.last, last.isBlankLine { code.removeLast() }
                blocks.append(.code(lang: "", text: code.joined(separator: "\n"), line: num))
                i = j
                continue
            }

            let t = String(raw.dropFirst(indent))

            // Fenced code
            if let f = Self.fenceOpen(t) {
                var code: [String] = []
                var j = i + 1
                while j < n {
                    let lt = lines[j].text
                    let ind = lt.leadingSpaceCount
                    if ind < 4 {
                        let s = lt.dropFirst(ind)
                        let run = s.prefix(while: { $0 == f.char }).count
                        if run >= f.len && s.dropFirst(run).allSatisfy({ $0 == " " || $0 == "\t" }) {
                            j += 1
                            break
                        }
                    }
                    code.append(String(lt.dropFirst(min(indent, ind))))
                    j += 1
                }
                var lang = String(f.info.split(separator: " ").first ?? "")
                lang = lang.trimmingCharacters(in: CharacterSet(charactersIn: "{}."))
                blocks.append(.code(lang: lang, text: code.joined(separator: "\n"), line: num))
                i = j
                continue
            }

            if let (level, content) = Self.atxHeading(t) {
                blocks.append(.heading(level: level, text: content, line: num))
                i += 1
                continue
            }

            if Self.isThematicBreak(t) {
                blocks.append(.rule(line: num))
                i += 1
                continue
            }

            // Block quote
            if t.hasPrefix(">") {
                var inner: [Line] = []
                var j = i
                var lastNonBlank = false
                while j < n {
                    let lt = lines[j].text
                    let ind = lt.leadingSpaceCount
                    if ind < 4, lt.dropFirst(ind).first == ">" {
                        var s = lt.dropFirst(ind + 1)
                        if s.first == " " { s = s.dropFirst() }
                        let str = expandLeadingTabs(String(s))
                        inner.append(Line(text: str, num: lines[j].num))
                        lastNonBlank = !str.isBlankLine
                        j += 1
                    } else if !lt.isBlankLine && lastNonBlank && !Self.startsNewBlock(lt) {
                        inner.append(lines[j]); j += 1
                    } else {
                        break
                    }
                }
                blocks.append(.quote(blocks: parse(inner), line: num))
                i = j
                continue
            }

            // List
            if let first = Self.listMarker(raw) {
                var items: [ListItem] = []
                var tight = true
                var j = i
                while j < n {
                    let lt = lines[j].text
                    guard let mk = Self.listMarker(lt), mk.ordered == first.ordered, mk.delim == first.delim else { break }
                    if Self.isThematicBreak(String(lt.dropFirst(lt.leadingSpaceCount))) { break }
                    let itemLine = lines[j].num
                    var itemLines: [Line] = []
                    let firstText = mk.empty ? "" : String(lt.dropFirst(min(mk.contentIndent, lt.count)))
                    itemLines.append(Line(text: firstText, num: itemLine))
                    j += 1
                    while j < n {
                        let lt2 = lines[j].text
                        if lt2.isBlankLine {
                            if mk.empty && itemLines.count == 1 { break }
                            itemLines.append(Line(text: "", num: lines[j].num)); j += 1
                            continue
                        }
                        let ind2 = lt2.leadingSpaceCount
                        if ind2 >= mk.contentIndent {
                            itemLines.append(Line(text: String(lt2.dropFirst(mk.contentIndent)), num: lines[j].num)); j += 1
                            continue
                        }
                        if let last = itemLines.last, !last.text.isBlankLine,
                           !Self.startsNewBlock(lt2), Self.listMarker(lt2) == nil {
                            itemLines.append(Line(text: String(lt2.dropFirst(ind2)), num: lines[j].num)); j += 1
                            continue
                        }
                        break
                    }
                    var trailing = 0
                    while itemLines.count > 1, itemLines.last!.text.isBlankLine {
                        itemLines.removeLast(); trailing += 1
                    }
                    // Task list item?
                    var task: Bool? = nil
                    let ft = itemLines[0].text
                    let lower = ft.lowercased()
                    if ft.hasPrefix("[ ] ") || ft == "[ ]" {
                        task = false
                    } else if lower.hasPrefix("[x] ") || lower == "[x]" {
                        task = true
                    }
                    if task != nil {
                        itemLines[0].text = String(ft.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    }
                    let itemBlocks = parse(itemLines)
                    let blankNums = Set(itemLines.filter { $0.text.isBlankLine }.map(\.num))
                    for b in itemBlocks.dropFirst() where blankNums.contains(b.line - 1) { tight = false }
                    items.append(ListItem(task: task, line: itemLine, blocks: itemBlocks))
                    if trailing > 0 {
                        if j < n, let nm = Self.listMarker(lines[j].text), nm.ordered == first.ordered, nm.delim == first.delim,
                           !Self.isThematicBreak(String(lines[j].text.dropFirst(lines[j].text.leadingSpaceCount))) {
                            tight = false
                        } else {
                            break
                        }
                    }
                }
                blocks.append(.list(ordered: first.ordered, start: first.start, tight: tight, items: items, line: num))
                i = j
                continue
            }

            // HTML block
            if let kind = Self.htmlBlockKind(t) {
                var html: [String] = []
                var j = i
                if let end = kind.end {
                    while j < n {
                        html.append(lines[j].text)
                        j += 1
                        if lines[j - 1].text.lowercased().contains(end) { break }
                    }
                } else {
                    while j < n && !lines[j].text.isBlankLine {
                        html.append(lines[j].text); j += 1
                    }
                }
                blocks.append(.html(html.joined(separator: "\n"), line: num))
                i = j
                continue
            }

            // Footnote definition
            if let m = Self.footnoteDef.match(t), let label = m[1] {
                var fl: [Line] = [Line(text: m[2] ?? "", num: num)]
                var j = i + 1
                while j < n {
                    let lt = lines[j].text
                    if lt.isBlankLine { fl.append(Line(text: "", num: lines[j].num)); j += 1; continue }
                    if lt.leadingSpaceCount >= 4 { fl.append(Line(text: String(lt.dropFirst(4)), num: lines[j].num)); j += 1; continue }
                    if let last = fl.last, !last.text.isBlankLine, !Self.startsNewBlock(lt),
                       !Self.footnoteDef.matches(lt.trimmed), !Self.refDef.matches(lt.trimmed) {
                        fl.append(Line(text: lt.trimmed, num: lines[j].num)); j += 1; continue
                    }
                    break
                }
                while fl.count > 1, fl.last!.text.isBlankLine { fl.removeLast() }
                ctx.footnoteDefs[ParseContext.normalizeLabel(label)] = parse(fl)
                i = j
                continue
            }

            // Link reference definition
            if let m = Self.refDef.match(t), let label = m[1], var url = m[2] {
                if url.hasPrefix("<") && url.hasSuffix(">") { url = String(url.dropFirst().dropLast()) }
                var title: String? = nil
                if let tt = m[3], tt.count >= 2 { title = String(tt.dropFirst().dropLast()) }
                let key = ParseContext.normalizeLabel(label)
                if ctx.refs[key] == nil { ctx.refs[key] = (url, title) }
                i += 1
                continue
            }

            // Table
            if let tbl = Self.tableAt(lines, i) {
                var rows: [[String]] = []
                var j = i + 2
                while j < n {
                    let lt = lines[j].text
                    if lt.isBlankLine || Self.startsNewBlock(lt) { break }
                    var cells = Self.splitRow(lt)
                    if cells.count < tbl.header.count {
                        cells += Array(repeating: "", count: tbl.header.count - cells.count)
                    } else if cells.count > tbl.header.count {
                        cells = Array(cells.prefix(tbl.header.count))
                    }
                    rows.append(cells)
                    j += 1
                }
                blocks.append(.table(header: tbl.header, align: tbl.align, rows: rows, line: num))
                i = j
                continue
            }

            // Paragraph (possibly a setext heading)
            var para: [String] = [t]
            var j = i + 1
            var setext = 0
            while j < n {
                let lt = lines[j].text
                if lt.isBlankLine { break }
                let ind = lt.leadingSpaceCount
                if ind < 4 {
                    let s = String(lt.dropFirst(ind)).trimmed
                    if !s.isEmpty && s.allSatisfy({ $0 == "=" }) { setext = 1; j += 1; break }
                    if !s.isEmpty && s.allSatisfy({ $0 == "-" }) { setext = 2; j += 1; break }
                }
                if Self.startsNewBlock(lt) { break }
                if Self.tableAt(lines, j) != nil { break }
                para.append(String(lt.dropFirst(ind)))
                j += 1
            }
            let text = para.joined(separator: "\n").trimmingTrailingWhitespace
            if setext > 0 {
                blocks.append(.heading(level: setext, text: text.trimmed, line: num))
            } else {
                blocks.append(.paragraph(text: text, line: num))
            }
            i = j
        }
        return blocks
    }
}
