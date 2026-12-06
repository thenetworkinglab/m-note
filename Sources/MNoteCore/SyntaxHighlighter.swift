// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

/// A small, dependency-free code highlighter. It is lexical (keywords, strings,
/// comments, numbers), not a real parser — good enough for reading docs.
public enum SyntaxHighlighter {
    struct Lang {
        var keywords: Set<String> = []
        var builtins: Set<String> = []
        var lineComments: [String] = []
        var blockComment: (String, String)? = nil
        var quotes: Set<Character> = ["\"", "'"]
        var tripleQuotes = false
        var hashNeedsSpace = false     // shell-style '#': only a comment at word start
        var caseInsensitive = false
        var variables = false          // $var
        var preprocessor = false       // #include etc.
    }

    private static func words(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

    private static let cKeywords = "auto break case char const continue default do double else enum extern float for goto if inline int long register restrict return short signed sizeof static struct switch typedef union unsigned void volatile while bool true false NULL size_t uint8_t uint16_t uint32_t uint64_t int8_t int16_t int32_t int64_t"

    private static let langs: [String: Lang] = {
        var d: [String: Lang] = [:]
        d["c"] = Lang(keywords: words(cKeywords), lineComments: ["//"], blockComment: ("/*", "*/"), preprocessor: true)
        d["cpp"] = Lang(keywords: words(cKeywords + " class namespace template typename public private protected virtual override new delete this using try catch throw nullptr constexpr noexcept operator friend explicit mutable static_cast dynamic_cast reinterpret_cast const_cast std final"), lineComments: ["//"], blockComment: ("/*", "*/"), preprocessor: true)
        d["objc"] = Lang(keywords: words(cKeywords + " @interface @implementation @end @property @synthesize @protocol @class self super nil YES NO id instancetype nonatomic strong weak copy readonly"), lineComments: ["//"], blockComment: ("/*", "*/"), preprocessor: true)
        d["swift"] = Lang(keywords: words("associatedtype class deinit enum extension fileprivate func import init inout internal let open operator private protocol public rethrows static struct subscript typealias var break case continue default defer do else fallthrough for guard if in repeat return switch where while as Any catch false is nil super self Self throw throws true try async await actor some any weak unowned lazy final override mutating nonmutating convenience required get set willSet didSet"), lineComments: ["//"], blockComment: ("/*", "*/"), quotes: ["\""])
        d["python"] = Lang(keywords: words("False None True and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield match case self"), builtins: words("print len range int str float list dict set tuple open isinstance super enumerate zip map filter sorted min max sum abs type bytes bytearray object"), lineComments: ["#"], tripleQuotes: true)
        d["js"] = Lang(keywords: words("break case catch class const continue debugger default delete do else export extends finally for function if import in instanceof let new return super switch this throw try typeof var void while with yield async await of null undefined true false static get set from as interface type enum implements private public protected readonly declare namespace abstract"), builtins: words("console window document Math JSON Promise Array Object String Number Boolean Map Set"), lineComments: ["//"], blockComment: ("/*", "*/"), quotes: ["\"", "'", "`"])
        d["json"] = Lang(keywords: words("true false null"), quotes: ["\""])
        d["go"] = Lang(keywords: words("break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var true false nil iota"), builtins: words("append cap close copy delete len make new panic print println recover string int int64 uint8 byte rune error bool float64"), lineComments: ["//"], blockComment: ("/*", "*/"), quotes: ["\"", "'", "`"])
        d["rust"] = Lang(keywords: words("as break const continue crate else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type unsafe use where while async await dyn Some None Ok Err"), lineComments: ["//"], blockComment: ("/*", "*/"), quotes: ["\""])
        d["java"] = Lang(keywords: words("abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for goto if implements import instanceof int interface long native new package private protected public return short static strictfp super switch synchronized this throw throws transient try void volatile while true false null var record"), lineComments: ["//"], blockComment: ("/*", "*/"))
        d["csharp"] = Lang(keywords: words("abstract as base bool break byte case catch char checked class const continue decimal default delegate do double else enum event explicit extern false finally fixed float for foreach goto if implicit in int interface internal is lock long namespace new null object operator out override params private protected public readonly ref return sbyte sealed short sizeof stackalloc static string struct switch this throw true try typeof uint ulong unchecked unsafe ushort using var virtual void volatile while async await"), lineComments: ["//"], blockComment: ("/*", "*/"))
        d["kotlin"] = Lang(keywords: words("as break class continue do else false for fun if in interface is null object package return super this throw true try typealias val var when while by catch constructor init companion data sealed override open private public internal protected suspend"), lineComments: ["//"], blockComment: ("/*", "*/"))
        d["ruby"] = Lang(keywords: words("BEGIN END alias and begin break case class def defined? do else elsif end ensure false for if in module next nil not or redo rescue retry return self super then true undef unless until when while yield require attr_accessor puts"), lineComments: ["#"])
        d["php"] = Lang(keywords: words("abstract and array as break case catch class const continue declare default do echo else elseif empty endif endforeach endwhile extends final for foreach function global if implements include interface isset namespace new or print private protected public require return static switch throw try unset use var while true false null"), lineComments: ["//", "#"], blockComment: ("/*", "*/"), variables: true)
        d["lua"] = Lang(keywords: words("and break do else elseif end false for function goto if in local nil not or repeat return then true until while"), lineComments: ["--"])
        d["perl"] = Lang(keywords: words("my our local sub if elsif else unless while until for foreach last next redo return use package require print"), lineComments: ["#"], hashNeedsSpace: true, variables: true)
        d["sh"] = Lang(keywords: words("if then else elif fi case esac for while until do done in function return exit export local readonly declare unset shift break continue echo cd set source alias sudo"), lineComments: ["#"], quotes: ["\"", "'", "`"], hashNeedsSpace: true, variables: true)
        d["sql"] = Lang(keywords: words("select from where insert into values update set delete create table drop alter add index primary key foreign references join inner left right outer on group by order having limit offset as and or not null is in like between distinct union all case when then else end begin commit rollback count sum avg min max view trigger grant revoke default unique"), lineComments: ["--"], blockComment: ("/*", "*/"), caseInsensitive: true)
        d["css"] = Lang(keywords: words("important inherit initial none auto"), blockComment: ("/*", "*/"))
        d["yaml"] = Lang(keywords: words("true false null yes no on off"), lineComments: ["#"], hashNeedsSpace: true)
        d["toml"] = Lang(keywords: words("true false"), lineComments: ["#"])
        d["ini"] = Lang(lineComments: [";", "#"])
        d["make"] = Lang(keywords: words("ifeq ifneq ifdef ifndef else endif include define endef export"), lineComments: ["#"], variables: true)
        d["asm"] = Lang(lineComments: [";", "!", "//"], blockComment: ("/*", "*/"), preprocessor: true)
        d["basic"] = Lang(keywords: words("print goto gosub if then else for next to step dim let input return end rem on cls data read restore stop and or not while wend sub function call open close"), quotes: ["\""], caseInsensitive: true)
        d["pascal"] = Lang(keywords: words("and array begin case const div do downto else end file for function goto if in label mod nil not of or packed procedure program record repeat set then to type until var while with uses unit interface implementation integer real boolean char string"), blockComment: ("{", "}"), quotes: ["'"], caseInsensitive: true)
        return d
    }()

    private static let aliases: [String: String] = [
        "h": "c", "c++": "cpp", "cc": "cpp", "hpp": "cpp", "cxx": "cpp", "objective-c": "objc", "m": "objc",
        "py": "python", "python3": "python", "javascript": "js", "jsx": "js", "ts": "js", "typescript": "js",
        "tsx": "js", "mjs": "js", "node": "js", "rs": "rust", "golang": "go", "rb": "ruby", "cs": "csharp",
        "c#": "csharp", "kt": "kotlin", "bash": "sh", "zsh": "sh", "shell": "sh", "console": "sh",
        "shellscript": "sh", "ksh": "sh", "csh": "sh", "pl": "perl", "yml": "yaml", "makefile": "make",
        "mk": "make", "s": "asm", "nasm": "asm", "x86asm": "asm", "assembly": "asm", "masm": "asm",
        "jsonc": "json", "json5": "json", "scss": "css", "less": "css", "conf": "ini", "cfg": "ini",
        "properties": "ini", "bas": "basic", "vb": "basic", "qbasic": "basic", "pas": "pascal", "delphi": "pascal",
        "mysql": "sql", "postgres": "sql", "postgresql": "sql", "sqlite": "sql",
    ]

    public static func highlight(_ code: String, lang rawLang: String) -> String {
        let lower = rawLang.lowercased()
        let key = aliases[lower] ?? lower
        if key == "diff" || key == "patch" { return highlightDiff(code) }
        if ["html", "xml", "svg", "plist", "xhtml", "vue"].contains(key) { return highlightMarkup(code) }
        guard let L = langs[key] else { return HTML.escape(code) }
        return highlight(code, L)
    }

    private static func span(_ cls: String, _ s: String) -> String {
        "<span class=\"hl-\(cls)\">\(HTML.escape(s))</span>"
    }

    private static func highlight(_ code: String, _ L: Lang) -> String {
        let c = Array(code)
        let n = c.count
        var out = ""
        var i = 0

        func startsWith(_ p: String, at k: Int) -> Bool {
            var k = k
            for ch in p {
                guard k < n, c[k] == ch else { return false }
                k += 1
            }
            return true
        }
        func atLineStart(_ k: Int) -> Bool {
            var j = k - 1
            while j >= 0 && (c[j] == " " || c[j] == "\t") { j -= 1 }
            return j < 0 || c[j] == "\n"
        }
        func isIdent(_ ch: Character) -> Bool { ch.isLetter || ch.isNumber || ch == "_" }

        while i < n {
            let ch = c[i]

            if let (open, close) = L.blockComment, startsWith(open, at: i) {
                var j = i + open.count
                while j < n && !startsWith(close, at: j) { j += 1 }
                j = min(n, j + close.count)
                out += span("com", String(c[i..<j])); i = j; continue
            }

            if let lc = L.lineComments.first(where: { startsWith($0, at: i) }),
               !(L.hashNeedsSpace && lc == "#" && i > 0 && !c[i - 1].isWhitespace) {
                var j = i
                while j < n && c[j] != "\n" { j += 1 }
                out += span("com", String(c[i..<j])); i = j; continue
            }

            if L.preprocessor && ch == "#" && atLineStart(i) {
                var j = i
                while j < n && c[j] != "\n" { j += 1 }
                out += span("meta", String(c[i..<j])); i = j; continue
            }

            if L.quotes.contains(ch) {
                var j: Int
                let triple = String(repeating: ch, count: 3)
                if L.tripleQuotes && startsWith(triple, at: i) {
                    j = i + 3
                    while j < n && !startsWith(triple, at: j) { if c[j] == "\\" { j += 1 }; j += 1 }
                    j = min(n, j + 3)
                } else {
                    j = i + 1
                    while j < n && c[j] != ch && (c[j] != "\n" || ch == "`") {
                        if c[j] == "\\" { j += 1 }
                        j += 1
                    }
                    j = min(n, j + 1)
                }
                out += span("str", String(c[i..<j])); i = j; continue
            }

            if ch.isASCII && ch.isNumber && (i == 0 || !isIdent(c[i - 1])) {
                var j = i
                while j < n && (isIdent(c[j]) || c[j] == ".") {
                    if c[j] == "." && !(j + 1 < n && c[j + 1].isNumber) { break }
                    j += 1
                }
                out += span("num", String(c[i..<j])); i = j; continue
            }

            if L.variables && ch == "$" && i + 1 < n {
                var j = i + 1
                if c[j] == "{" || c[j] == "(" {
                    let close: Character = c[j] == "{" ? "}" : ")"
                    while j < n && c[j] != close && c[j] != "\n" { j += 1 }
                    j = min(n, j + 1)
                } else {
                    while j < n && (isIdent(c[j]) || (j == i + 1 && "@#?!$*0123456789".contains(c[j]))) { j += 1 }
                }
                if j > i + 1 { out += span("var", String(c[i..<j])); i = j; continue }
            }

            if ch.isLetter || ch == "_" || (ch == "@" && i + 1 < n && c[i + 1].isLetter) {
                var j = i + 1
                while j < n && (isIdent(c[j]) || c[j] == "?") {
                    if c[j] == "?" && !L.keywords.contains(String(c[i..<j]) + "?") { break }
                    j += 1
                }
                let word = String(c[i..<j])
                let key = L.caseInsensitive ? word.lowercased() : word
                if L.keywords.contains(key) {
                    out += span("kw", word)
                } else if L.builtins.contains(key) {
                    out += span("bi", word)
                } else {
                    var k = j
                    while k < n && c[k] == " " { k += 1 }
                    if k < n && c[k] == "(" {
                        out += span("fn", word)
                    } else if word.first!.isUppercase && word.count > 1 && !L.caseInsensitive {
                        out += span("ty", word)
                    } else {
                        out += HTML.escape(word)
                    }
                }
                i = j; continue
            }

            out += HTML.escape(String(ch))
            i += 1
        }
        return out
    }

    private static func highlightDiff(_ code: String) -> String {
        code.components(separatedBy: "\n").map { line -> String in
            if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("diff ") || line.hasPrefix("index ") {
                return span("meta", line)
            }
            if line.hasPrefix("@@") { return span("fn", line) }
            if line.hasPrefix("+") { return span("add", line) }
            if line.hasPrefix("-") { return span("del", line) }
            return HTML.escape(line)
        }.joined(separator: "\n")
    }

    private static func highlightMarkup(_ code: String) -> String {
        let c = Array(code)
        let n = c.count
        var out = ""
        var i = 0
        while i < n {
            if c[i] == "<" {
                if i + 3 < n && c[i + 1] == "!" && c[i + 2] == "-" && c[i + 3] == "-" {
                    var j = i + 4
                    while j + 2 < n && !(c[j] == "-" && c[j + 1] == "-" && c[j + 2] == ">") { j += 1 }
                    j = min(n, j + 3)
                    out += span("com", String(c[i..<j])); i = j; continue
                }
                // tag
                var j = i + 1
                if j < n && (c[j] == "/" || c[j] == "?" || c[j] == "!") { j += 1 }
                let nameStart = j
                while j < n && (c[j].isLetter || c[j].isNumber || c[j] == "-" || c[j] == ":" || c[j] == "_") { j += 1 }
                out += HTML.escape(String(c[i..<nameStart]))
                out += span("tag", String(c[nameStart..<j]))
                i = j
                while i < n && c[i] != ">" {
                    if c[i] == "\"" || c[i] == "'" {
                        let q = c[i]
                        var k = i + 1
                        while k < n && c[k] != q { k += 1 }
                        k = min(n, k + 1)
                        out += span("str", String(c[i..<k])); i = k
                    } else if c[i].isLetter {
                        var k = i
                        while k < n && (c[k].isLetter || c[k].isNumber || c[k] == "-" || c[k] == ":" || c[k] == "_") { k += 1 }
                        out += span("attr", String(c[i..<k])); i = k
                    } else {
                        out += HTML.escape(String(c[i])); i += 1
                    }
                }
                if i < n { out += "&gt;"; i += 1 }
                continue
            }
            out += HTML.escape(String(c[i]))
            i += 1
        }
        return out
    }
}
