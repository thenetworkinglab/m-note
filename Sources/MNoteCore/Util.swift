// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

enum HTML {
    static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf8.count)
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(ch)
            }
        }
        return out
    }

    private static let urlSafe: Set<Unicode.Scalar> = {
        var s = Set<Unicode.Scalar>()
        for u in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~:/?#[]@!$&'()*+,;=%".unicodeScalars {
            s.insert(u)
        }
        return s
    }()

    /// Percent-encode a URL for use in an attribute, keeping existing %XX escapes.
    static func url(_ s: String) -> String {
        var out = ""
        for scalar in s.unicodeScalars {
            if urlSafe.contains(scalar) {
                out.unicodeScalars.append(scalar)
            } else {
                for b in String(scalar).utf8 { out += String(format: "%%%02X", b) }
            }
        }
        return escape(out)
    }

    private static let tagRegex = try! NSRegularExpression(pattern: "<[^>]*>")

    static func stripTags(_ s: String) -> String {
        let ns = s as NSString
        return tagRegex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns.length), withTemplate: "")
    }

    static func unescapeBasic(_ s: String) -> String {
        s.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}

/// GitHub-style heading slug.
func slugify(_ text: String) -> String {
    var out = ""
    for ch in text.lowercased() {
        if ch.isLetter || ch.isNumber || ch == "-" || ch == "_" {
            out.append(ch)
        } else if ch == " " {
            out.append("-")
        }
    }
    return out
}

let asciiPunctuation: Set<Character> = Set("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~")

func isPunct(_ ch: Character) -> Bool {
    ch.isPunctuation || ch.isSymbol
}

extension String {
    var leadingSpaceCount: Int {
        var n = 0
        for ch in self {
            if ch == " " { n += 1 } else { break }
        }
        return n
    }

    var isBlankLine: Bool {
        allSatisfy { $0 == " " || $0 == "\t" }
    }

    var trimmingTrailingWhitespace: String {
        var s = self
        while let last = s.last, last == " " || last == "\t" || last == "\n" { s.removeLast() }
        return s
    }

    var trimmed: String { trimmingCharacters(in: .whitespaces) }
}

/// Expand tabs in leading whitespace to spaces (tab stop 4).
func expandLeadingTabs(_ line: String) -> String {
    guard line.contains("\t") else { return line }
    var out = ""
    var col = 0
    var idx = line.startIndex
    while idx < line.endIndex {
        let ch = line[idx]
        if ch == " " {
            out.append(" "); col += 1
        } else if ch == "\t" {
            let n = 4 - (col % 4)
            out += String(repeating: " ", count: n); col += n
        } else {
            break
        }
        idx = line.index(after: idx)
    }
    out += line[idx...]
    return out
}

final class Rx {
    let re: NSRegularExpression
    init(_ pattern: String, _ options: NSRegularExpression.Options = []) {
        re = try! NSRegularExpression(pattern: pattern, options: options)
    }

    /// Returns capture groups (index 0 = whole match) or nil.
    func match(_ s: String) -> [String?]? {
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }

    func matches(_ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }
}
