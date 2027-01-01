// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation
import MNoteCore

// mdrender [--standalone] [file.md]   (reads stdin when no file is given)
var args = Array(CommandLine.arguments.dropFirst())
let standalone = args.contains("--standalone")
args.removeAll { $0 == "--standalone" }

if args.contains("-h") || args.contains("--help") {
    print("usage: mdrender [--standalone] [file.md]\nRenders Markdown to HTML on stdout.")
    exit(0)
}

let source: String
if let path = args.first {
    guard let data = FileManager.default.contents(atPath: path) else {
        FileHandle.standardError.write("mdrender: cannot read \(path)\n".data(using: .utf8)!)
        exit(1)
    }
    source = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
} else {
    source = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
}

let r = Markdown.render(source, mdx: Markdown.isMDX(args.first.map { URL(fileURLWithPath: $0) }))
if standalone {
    let fallback = args.first.map { ($0 as NSString).lastPathComponent } ?? "Document"
    print(PreviewTemplate.standalone(body: r.html, title: r.title ?? fallback), terminator: "")
} else {
    print(r.html, terminator: "")
}
