// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

public struct MarkdownRendering {
    /// Body HTML (no <html>/<head>).
    public let html: String
    /// Plain text of the first level-1 heading, if any.
    public let title: String?
    /// Top-level headings in document order (for an outline).
    public let headings: [MarkdownHeading]
}

public struct MarkdownHeading: Equatable, Sendable {
    public let level: Int
    public let title: String
    /// 0-based source line.
    public let line: Int
}

public enum Markdown {
    /// File name extensions we open.
    public static let fileExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtxt", "mdtext", "mdx", "txt"]

    public static func isMDX(_ file: URL?) -> Bool { file?.pathExtension.lowercased() == "mdx" }

    public static func render(_ source: String, mdx: Bool = false) -> MarkdownRendering {
        var src = source
        if src.hasPrefix("\u{FEFF}") { src.removeFirst() }
        src = src.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        src = src.replacingOccurrences(of: "\u{0}", with: "\u{FFFD}")
        if mdx { src = MDX.markdown(src) }
        let lines = src.components(separatedBy: "\n").enumerated().map { Line(text: expandLeadingTabs($1), num: $0) }
        let ctx = ParseContext()
        let blocks = BlockParser(ctx: ctx).parse(lines)
        let renderer = HTMLRenderer(ctx: ctx)
        var html = blocks.map { renderer.render($0, top: true) }.joined(separator: "\n")
        if let fn = renderer.footnotesSection() { html += "\n" + fn }
        return MarkdownRendering(html: html + "\n", title: renderer.firstH1, headings: renderer.headings)
    }

    public static func html(_ source: String, mdx: Bool = false) -> String { render(source, mdx: mdx).html }

    /// Decodes a file: UTF-8 first, falling back to Mac Roman for old files.
    public static func text(from data: Data) -> String {
        String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .macOSRoman)
            ?? String(decoding: data, as: UTF8.self)
    }
}

final class HTMLRenderer {
    let ctx: ParseContext
    private var slugCounts: [String: Int] = [:]
    private var footnoteOrder: [String] = []
    private var footnoteRefCounts: [String: Int] = [:]
    var firstH1: String?
    var headings: [MarkdownHeading] = []

    init(ctx: ParseContext) { self.ctx = ctx }

    func inline(_ s: String) -> String { InlineParser(s, renderer: self).render() }

    func ref(_ label: String) -> (url: String, title: String?)? {
        ctx.refs[ParseContext.normalizeLabel(label)]
    }

    func footnoteRef(_ label: String) -> String? {
        let key = ParseContext.normalizeLabel(label)
        guard ctx.footnoteDefs[key] != nil else { return nil }
        if !footnoteOrder.contains(key) { footnoteOrder.append(key) }
        let idx = footnoteOrder.firstIndex(of: key)! + 1
        let count = (footnoteRefCounts[key] ?? 0) + 1
        footnoteRefCounts[key] = count
        let refID = count > 1 ? "fnref-\(idx)-\(count)" : "fnref-\(idx)"
        return "<sup class=\"footnote-ref\"><a href=\"#fn-\(idx)\" id=\"\(refID)\">\(idx)</a></sup>"
    }

    func footnotesSection() -> String? {
        guard !footnoteOrder.isEmpty else { return nil }
        var items: [String] = []
        var k = 0
        while k < footnoteOrder.count {   // footnotes may reference further footnotes
            let key = footnoteOrder[k]
            let idx = k + 1
            var body = (ctx.footnoteDefs[key] ?? []).map { render($0, top: false) }.joined(separator: "\n")
            var backrefs = " <a href=\"#fnref-\(idx)\" class=\"footnote-backref\" aria-label=\"Back to reference\">↩</a>"
            let refs = footnoteRefCounts[key] ?? 1
            if refs > 1 {
                for r in 2...refs {
                    backrefs += " <a href=\"#fnref-\(idx)-\(r)\" class=\"footnote-backref\">↩<sup>\(r)</sup></a>"
                }
            }
            if body.hasSuffix("</p>") {
                body = String(body.dropLast(4)) + backrefs + "</p>"
            } else {
                body += "<p>" + backrefs + "</p>"
            }
            items.append("<li id=\"fn-\(idx)\">\n\(body)\n</li>")
            k += 1
        }
        return "<section class=\"footnotes\">\n<ol>\n" + items.joined(separator: "\n") + "\n</ol>\n</section>"
    }

    private func uniqueSlug(_ text: String) -> String {
        var base = slugify(HTML.unescapeBasic(HTML.stripTags(text)))
        if base.isEmpty { base = "section" }
        if let n = slugCounts[base] {
            slugCounts[base] = n + 1
            return "\(base)-\(n)"
        }
        slugCounts[base] = 1
        return base
    }

    private static let calloutRe = Rx(#"^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\][ \t]*(?:\n|$)"#, [.caseInsensitive])
    private static let calloutTitles: [String: String] = [
        "note": "Note", "tip": "Tip", "important": "Important", "warning": "Warning", "caution": "Caution",
    ]

    func render(_ b: Block, top: Bool) -> String {
        let la = top ? " data-line=\"\(b.line)\"" : ""
        switch b {
        case let .heading(level, text, _):
            let inner = inline(text)
            let plain = HTML.unescapeBasic(HTML.stripTags(inner))
            if level == 1 && firstH1 == nil { firstH1 = plain }
            if top { headings.append(MarkdownHeading(level: level, title: plain, line: b.line)) }
            let id = uniqueSlug(inner)
            return "<h\(level) id=\"\(HTML.escape(id))\"\(la)>\(inner)</h\(level)>"

        case let .paragraph(text, _):
            return "<p\(la)>\(inline(text))</p>"

        case let .code(lang, text, _):
            let cls = lang.isEmpty ? "" : " class=\"language-\(HTML.escape(lang))\""
            let body = SyntaxHighlighter.highlight(text, lang: lang)
            return "<pre\(la)><code\(cls)>\(body)\n</code></pre>"

        case let .quote(blocks, _):
            if case let .paragraph(text, pl)? = blocks.first, let m = Self.calloutRe.match(text), let kind = m[1]?.lowercased() {
                let rest = String(text.dropFirst(m[0]!.count))
                var innerBlocks = Array(blocks.dropFirst())
                if !rest.trimmed.isEmpty { innerBlocks.insert(.paragraph(text: rest, line: pl), at: 0) }
                let inner = innerBlocks.map { render($0, top: false) }.joined(separator: "\n")
                return "<div class=\"callout callout-\(kind)\"\(la)>\n<p class=\"callout-title\">\(Self.calloutTitles[kind] ?? kind)</p>\n\(inner)\n</div>"
            }
            let inner = blocks.map { render($0, top: false) }.joined(separator: "\n")
            return "<blockquote\(la)>\n\(inner)\n</blockquote>"

        case let .list(ordered, start, tight, items, _):
            let tag = ordered ? "ol" : "ul"
            let startAttr = (ordered && start != 1) ? " start=\"\(start)\"" : ""
            let hasTasks = items.contains { $0.task != nil }
            let cls = hasTasks ? " class=\"contains-task-list\"" : ""
            var out = "<\(tag)\(startAttr)\(cls)\(la)>\n"
            for item in items {
                var parts: [String] = []
                for (k, blk) in item.blocks.enumerated() {
                    if tight, case let .paragraph(text, _) = blk {
                        parts.append(inline(text))
                    } else {
                        parts.append((k == 0 ? "\n" : "") + render(blk, top: false))
                    }
                }
                var content = parts.joined(separator: "\n")
                if let task = item.task {
                    let box = "<input type=\"checkbox\" data-task-line=\"\(item.line)\"\(task ? " checked" : "") /> "
                    if content.hasPrefix("\n<p>") {
                        content = "\n<p>" + box + content.dropFirst(4)
                    } else {
                        content = box + content
                    }
                    out += "<li class=\"task-list-item\">\(content)</li>\n"
                } else {
                    if content.hasPrefix("\n") && !content.hasSuffix("\n") { content += "\n" }
                    out += "<li>\(content)</li>\n"
                }
            }
            return out + "</\(tag)>"

        case .rule:
            return "<hr\(la) />"

        case let .table(header, align, rows, _):
            func style(_ k: Int) -> String {
                switch k < align.count ? align[k] : .none {
                case .none: return ""
                case .left: return " style=\"text-align:left\""
                case .center: return " style=\"text-align:center\""
                case .right: return " style=\"text-align:right\""
                }
            }
            var out = "<div class=\"table-wrap\"\(la)><table>\n<thead>\n<tr>\n"
            for (k, h) in header.enumerated() { out += "<th\(style(k))>\(inline(h))</th>\n" }
            out += "</tr>\n</thead>\n"
            if !rows.isEmpty {
                out += "<tbody>\n"
                for row in rows {
                    out += "<tr>\n"
                    for (k, cell) in row.enumerated() { out += "<td\(style(k))>\(inline(cell))</td>\n" }
                    out += "</tr>\n"
                }
                out += "</tbody>\n"
            }
            return out + "</table></div>"

        case let .html(raw, _):
            return raw
        }
    }
}
