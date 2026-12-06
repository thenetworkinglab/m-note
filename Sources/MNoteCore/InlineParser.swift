// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

/// Inline Markdown -> HTML (CommonMark-style emphasis algorithm, GFM extensions).
final class InlineParser {
    final class Node {
        enum Kind { case text, html, delim }
        let kind: Kind
        var text: String
        var char: Character = " "
        var count = 0
        var origCount = 0
        var canOpen = false
        var canClose = false
        var before = ""
        var after = ""
        init(_ kind: Kind, _ text: String) { self.kind = kind; self.text = text }
    }

    private let c: [Character]
    private let n: Int
    private var i = 0
    private var nodes: [Node] = []
    private var buf = ""
    private unowned let r: HTMLRenderer
    private let inLink: Bool

    init(_ s: String, renderer: HTMLRenderer, inLink: Bool = false) {
        c = Array(s)
        n = c.count
        r = renderer
        self.inLink = inLink
    }

    func render() -> String {
        while i < n {
            let ch = c[i]
            switch ch {
            case "\\": escapeSeq()
            case "`": codeSpan()
            case "*", "_": delimRun()
            case "~":
                if i + 1 < n && c[i + 1] == "~" { delimRun() } else { buf.append("~"); i += 1 }
            case "!":
                if i + 1 < n, c[i + 1] == "[", link(image: true) {} else { buf.append("!"); i += 1 }
            case "[":
                if !link(image: false) { buf.append("["); i += 1 }
            case "<":
                if !angle() { buf += "&lt;"; i += 1 }
            case ">": buf += "&gt;"; i += 1
            case "\"": buf += "&quot;"; i += 1
            case "&": entity()
            case "\n": newline()
            case "h", "H", "w", "W":
                if !bareURL() { buf.append(ch); i += 1 }
            default:
                buf.append(ch); i += 1
            }
        }
        flush()
        processEmphasis()
        var out = ""
        for nd in nodes {
            switch nd.kind {
            case .delim: out += nd.before + String(repeating: nd.char, count: nd.count) + nd.after
            default: out += nd.text
            }
        }
        return out
    }

    // MARK: - Helpers

    private func flush() {
        if !buf.isEmpty { nodes.append(Node(.text, buf)); buf = "" }
    }

    private func emit(_ html: String) {
        flush()
        nodes.append(Node(.html, html))
    }

    private func skipLeadingSpaces() {
        while i < n && (c[i] == " " || c[i] == "\t") { i += 1 }
    }

    private func escapeSeq() {
        if i + 1 < n {
            let nx = c[i + 1]
            if nx == "\n" {
                while buf.hasSuffix(" ") { buf.removeLast() }
                emit("<br />\n"); i += 2; skipLeadingSpaces(); return
            }
            if asciiPunctuation.contains(nx) {
                buf += HTML.escape(String(nx)); i += 2; return
            }
        }
        buf.append("\\"); i += 1
    }

    private func newline() {
        var trailing = 0
        while buf.hasSuffix(" ") { buf.removeLast(); trailing += 1 }
        if trailing >= 2 { emit("<br />\n") } else { buf.append("\n") }
        i += 1
        skipLeadingSpaces()
    }

    private func codeSpan() {
        var run = 0
        while i < n && c[i] == "`" { run += 1; i += 1 }
        var j = i
        while j < n {
            if c[j] == "`" {
                let k = j
                var m = 0
                while j < n && c[j] == "`" { m += 1; j += 1 }
                if m == run {
                    var content = String(c[i..<k]).replacingOccurrences(of: "\n", with: " ")
                    if content.count >= 2, content.first == " ", content.last == " ", !content.allSatisfy({ $0 == " " }) {
                        content = String(content.dropFirst().dropLast())
                    }
                    emit("<code>" + HTML.escape(content) + "</code>")
                    i = j
                    return
                }
            } else {
                j += 1
            }
        }
        buf += String(repeating: "`", count: run)
    }

    private func delimRun() {
        let ch = c[i]
        let start = i
        while i < n && c[i] == ch { i += 1 }
        let count = i - start
        if ch == "~" && count != 2 {
            buf += String(repeating: "~", count: count)
            return
        }
        let before: Character = start > 0 ? c[start - 1] : " "
        let after: Character = i < n ? c[i] : " "
        let bWS = before.isWhitespace, aWS = after.isWhitespace
        let bP = isPunct(before), aP = isPunct(after)
        let left = !aWS && (!aP || bWS || bP)
        let right = !bWS && (!bP || aWS || aP)
        let node = Node(.delim, "")
        node.char = ch
        node.count = count
        node.origCount = count
        if ch == "_" {
            node.canOpen = left && (!right || bP)
            node.canClose = right && (!left || aP)
        } else {
            node.canOpen = left
            node.canClose = right
        }
        flush()
        nodes.append(node)
    }

    private func processEmphasis() {
        var ci = 0
        while ci < nodes.count {
            let closer = nodes[ci]
            guard closer.kind == .delim, closer.canClose, closer.count > 0 else { ci += 1; continue }
            var found = -1
            var oi = ci - 1
            while oi >= 0 {
                let o = nodes[oi]
                if o.kind == .delim, o.char == closer.char, o.canOpen, o.count > 0 {
                    if closer.char == "~" {
                        if o.count == closer.count { found = oi; break }
                    } else {
                        let oddMatch = (o.canClose || closer.canOpen)
                            && (o.origCount + closer.origCount) % 3 == 0
                            && !(o.origCount % 3 == 0 && closer.origCount % 3 == 0)
                        if !oddMatch { found = oi; break }
                    }
                }
                oi -= 1
            }
            if found < 0 { ci += 1; continue }
            let o = nodes[found]
            let use: Int
            let tag: String
            if closer.char == "~" {
                use = 2; tag = "del"
            } else {
                use = (o.count >= 2 && closer.count >= 2) ? 2 : 1
                tag = use == 2 ? "strong" : "em"
            }
            o.count -= use
            closer.count -= use
            o.after = "<\(tag)>" + o.after
            closer.before += "</\(tag)>"
            for k in (found + 1)..<ci where nodes[k].kind == .delim {
                nodes[k].canOpen = false
                nodes[k].canClose = false
            }
            if closer.count == 0 { ci += 1 }
        }
    }

    // MARK: - Links & images

    private func matchBracket(_ open: Int) -> Int? {
        var depth = 0
        var j = open
        while j < n {
            let ch = c[j]
            if ch == "\\" { j += 2; continue }
            if ch == "`" {
                var run = 0
                while j < n && c[j] == "`" { run += 1; j += 1 }
                var k = j
                var found = false
                while k < n {
                    if c[k] == "`" {
                        var m = 0
                        while k < n && c[k] == "`" { m += 1; k += 1 }
                        if m == run { found = true; break }
                    } else { k += 1 }
                }
                if found { j = k }
                continue
            }
            if ch == "[" {
                depth += 1
            } else if ch == "]" {
                depth -= 1
                if depth == 0 { return j }
            }
            j += 1
        }
        return nil
    }

    private func skipWS(_ j: inout Int) {
        while j < n && (c[j] == " " || c[j] == "\t" || c[j] == "\n") { j += 1 }
    }

    private func inlineDest(_ p: Int) -> (dest: String, title: String?, end: Int)? {
        var j = p
        skipWS(&j)
        var dest = ""
        if j < n && c[j] == "<" {
            j += 1
            while j < n && c[j] != ">" && c[j] != "\n" {
                if c[j] == "\\" && j + 1 < n { dest.append(c[j + 1]); j += 2; continue }
                dest.append(c[j]); j += 1
            }
            guard j < n && c[j] == ">" else { return nil }
            j += 1
        } else {
            var depth = 0
            while j < n {
                let ch = c[j]
                if ch == " " || ch == "\t" || ch == "\n" { break }
                if ch == "\\" && j + 1 < n && asciiPunctuation.contains(c[j + 1]) { dest.append(c[j + 1]); j += 2; continue }
                if ch == "(" { depth += 1 }
                if ch == ")" {
                    if depth == 0 { break }
                    depth -= 1
                }
                dest.append(ch); j += 1
            }
        }
        let beforeTitle = j
        skipWS(&j)
        var title: String? = nil
        if j < n, j > beforeTitle, c[j] == "\"" || c[j] == "'" || c[j] == "(" {
            let closeQ: Character = c[j] == "(" ? ")" : c[j]
            j += 1
            var t = ""
            while j < n && c[j] != closeQ {
                if c[j] == "\\" && j + 1 < n { t.append(c[j + 1]); j += 2; continue }
                t.append(c[j]); j += 1
            }
            guard j < n else { return nil }
            j += 1
            title = t
            skipWS(&j)
        }
        guard j < n && c[j] == ")" else { return nil }
        return (dest, title, j + 1)
    }

    private func link(image: Bool) -> Bool {
        if inLink && !image { return false }
        let open = image ? i + 1 : i
        guard let close = matchBracket(open) else { return false }
        let inner = String(c[(open + 1)..<close])

        if !image, inner.hasPrefix("^"), !(close + 1 < n && c[close + 1] == "(") {
            if let html = r.footnoteRef(String(inner.dropFirst())) {
                emit(html); i = close + 1; return true
            }
        }

        var dest: String? = nil
        var title: String? = nil
        var end = close + 1
        if close + 1 < n, c[close + 1] == "(", let d = inlineDest(close + 2) {
            dest = d.dest; title = d.title; end = d.end
        }
        if dest == nil {
            if close + 1 < n, c[close + 1] == "[", let lc = matchBracket(close + 1) {
                let l = String(c[(close + 2)..<lc])
                let label = l.isEmpty ? inner : l
                guard let ref = r.ref(label) else { return false }
                dest = ref.url; title = ref.title; end = lc + 1
            } else if let ref = r.ref(inner) {
                dest = ref.url; title = ref.title; end = close + 1
            } else {
                return false
            }
        }
        let titleAttr = title.map { " title=\"\(HTML.escape($0))\"" } ?? ""
        let content = InlineParser(inner, renderer: r, inLink: true).render()
        if image {
            let alt = HTML.stripTags(content)
            emit("<img src=\"\(HTML.url(dest!))\" alt=\"\(alt)\"\(titleAttr) />")
        } else {
            emit("<a href=\"\(HTML.url(dest!))\"\(titleAttr)>\(content)</a>")
        }
        i = end
        return true
    }

    // MARK: - Autolinks, raw HTML, entities

    private static let uriRe = Rx(#"^[A-Za-z][A-Za-z0-9+.\-]{1,31}:[^\s<>]*$"#)
    private static let emailRe = Rx(#"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$"#)
    private static let htmlTagRe = Rx(#"^(?:<[A-Za-z][A-Za-z0-9-]*(?:\s+[A-Za-z_:][A-Za-z0-9_.:-]*(?:\s*=\s*(?:[^\s"'=<>`]+|'[^']*'|"[^"]*"))?)*\s*/?>|</[A-Za-z][A-Za-z0-9-]*\s*>|<!--[\s\S]*?-->|<\?[\s\S]*?\?>|<![A-Za-z]+[^>]*>|<!\[CDATA\[[\s\S]*?\]\]>)"#)
    private static let entityRe = Rx(#"^&(?:#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[A-Za-z][A-Za-z0-9]{1,31});"#)

    private func angle() -> Bool {
        // Autolink <scheme:...> or <email>
        var j = i + 1
        while j < n && c[j] != ">" && c[j] != "<" && !c[j].isWhitespace { j += 1 }
        if j < n && c[j] == ">" && j > i + 1 {
            let inner = String(c[(i + 1)..<j])
            if !inLink && Self.uriRe.matches(inner) {
                emit("<a href=\"\(HTML.url(inner))\">\(HTML.escape(inner))</a>"); i = j + 1; return true
            }
            if !inLink && Self.emailRe.matches(inner) {
                emit("<a href=\"mailto:\(HTML.url(inner))\">\(HTML.escape(inner))</a>"); i = j + 1; return true
            }
        }
        // Raw inline HTML
        let rest = String(c[i..<min(n, i + 4000)])
        let ns = rest as NSString
        if let m = Self.htmlTagRe.re.firstMatch(in: rest, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: m.range)
            emit(tag)
            i += tag.count
            return true
        }
        return false
    }

    private func entity() {
        let rest = String(c[i..<min(n, i + 40)])
        if let m = Self.entityRe.match(rest), let e = m[0] {
            buf += e
            i += e.count
        } else {
            buf += "&amp;"; i += 1
        }
    }

    private func bareURL() -> Bool {
        if inLink { return false }
        if i > 0 {
            let p = c[i - 1]
            if !(p.isWhitespace || p == "(" || p == "*" || p == "_" || p == "~" || p == "\"" || p == "'") { return false }
        }
        let head = String(c[i..<min(n, i + 8)]).lowercased()
        let isWWW = head.hasPrefix("www.")
        guard head.hasPrefix("http://") || head.hasPrefix("https://") || isWWW else { return false }
        var j = i
        while j < n && !c[j].isWhitespace && c[j] != "<" { j += 1 }
        var url = Array(c[i..<j])
        while let last = url.last {
            if "?!.,:*_~'\";".contains(last) {
                url.removeLast()
            } else if last == ")" {
                let opens = url.filter { $0 == "(" }.count
                let closes = url.filter { $0 == ")" }.count
                if closes > opens { url.removeLast() } else { break }
            } else { break }
        }
        let s = String(url)
        let minLen = isWWW ? 6 : (head.hasPrefix("https") ? 10 : 9)
        guard s.count >= minLen else { return false }
        let href = isWWW ? "http://" + s : s
        emit("<a href=\"\(HTML.url(href))\">\(HTML.escape(s))</a>")
        i += url.count
        return true
    }
}
