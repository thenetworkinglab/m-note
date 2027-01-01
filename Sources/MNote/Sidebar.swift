// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import SwiftUI
import MNoteCore

enum SidebarTab: String, CaseIterable, Identifiable {
    case outline, help
    var id: String { rawValue }
    var title: String { self == .outline ? "Outline" : "Markdown Help" }
}

struct Sidebar: View {
    @ObservedObject var controller: DocumentController
    @AppStorage("sidebarTab") private var tab: SidebarTab = .outline

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                ForEach(SidebarTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            switch tab {
            case .outline: OutlineList(controller: controller)
            case .help: HelpList(controller: controller)
            }
        }
    }
}

// MARK: - Outline

private struct OutlineList: View {
    @ObservedObject var controller: DocumentController

    var body: some View {
        if controller.outline.isEmpty {
            VStack(spacing: 6) {
                Spacer()
                Text("No headings yet").foregroundStyle(.secondary)
                Text("Lines starting with # become headings and show up here.")
                    .font(.caption).foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
        } else {
            List {
                ForEach(Array(controller.outline.enumerated()), id: \.offset) { _, h in
                    Button {
                        controller.jumpTo(line: h.line)
                    } label: {
                        Text(h.title.isEmpty ? "(untitled)" : h.title)
                            .font(h.level == 1 ? .body.weight(.semibold) : .body)
                            .foregroundStyle(h.level <= 2 ? .primary : .secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.leading, CGFloat(min(h.level, 6) - 1) * 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(h.title)
                }
            }
            .listStyle(.sidebar)
        }
    }
}

// MARK: - Markdown help (click to insert)

private struct HelpItem: Identifiable {
    let id = UUID()
    let name: String
    let syntax: String
    var shortcut: String = ""
    let apply: @MainActor (DocumentController) -> Void
}

private extension NSRange {
    static func of(_ needle: String, in hay: String) -> NSRange { (hay as NSString).range(of: needle) }
}

@MainActor
private let helpSections: [(String, [HelpItem])] = [
    ("Text", [
        HelpItem(name: "Bold", syntax: "**bold**", shortcut: "⌘B") { $0.wrapSelection("**", "**", placeholder: "bold text") },
        HelpItem(name: "Italic", syntax: "*italic*", shortcut: "⌘I") { $0.wrapSelection("*", "*", placeholder: "italic text") },
        HelpItem(name: "Underline", syntax: "<u>underline</u>", shortcut: "⌘U") { $0.wrapSelection("<u>", "</u>", placeholder: "text") },
        HelpItem(name: "Strikethrough", syntax: "~~struck~~", shortcut: "⇧⌘X") { $0.wrapSelection("~~", "~~", placeholder: "text") },
        HelpItem(name: "Inline code", syntax: "`code`", shortcut: "⇧⌘K") { $0.wrapSelection("`", "`", placeholder: "code") },
        HelpItem(name: "Link", syntax: "[text](https://…)", shortcut: "⌘K") { $0.insertLink() },
        HelpItem(name: "Image", syntax: "![alt](picture.png)") { c in
            let s = "![description](picture.png)"
            c.insertSnippet(s, select: .of("picture.png", in: s))
        },
    ]),
    ("Blocks", [
        HelpItem(name: "Heading", syntax: "# Big  ## Smaller", shortcut: "⌥⌘1–3") { c in
            let s = "## Heading"
            c.insertSnippet(s, select: .of("Heading", in: s), block: true)
        },
        HelpItem(name: "Bulleted list", syntax: "- item", shortcut: "⌥⌘L") { c in
            let s = "- First item\n- Second item"
            c.insertSnippet(s, select: .of("First item", in: s), block: true)
        },
        HelpItem(name: "Numbered list", syntax: "1. item") { c in
            let s = "1. First\n2. Second"
            c.insertSnippet(s, select: .of("First", in: s), block: true)
        },
        HelpItem(name: "Checkbox", syntax: "- [ ] to do   - [x] done", shortcut: "⌥⌘T") { c in
            let s = "- [ ] Something to do\n- [x] Something done"
            c.insertSnippet(s, select: .of("Something to do", in: s), block: true)
        },
        HelpItem(name: "Quote", syntax: "> quoted text", shortcut: "⌘'") { c in
            let s = "> Quoted text"
            c.insertSnippet(s, select: .of("Quoted text", in: s), block: true)
        },
        HelpItem(name: "Note box", syntax: "> [!NOTE]") { c in
            let s = "> [!NOTE]\n> Something worth knowing."
            c.insertSnippet(s, select: .of("Something worth knowing.", in: s), block: true)
        },
        HelpItem(name: "Code block", syntax: "```python … ```") { c in
            let s = "```\ncode goes here\n```"
            c.insertSnippet(s, select: .of("code goes here", in: s), block: true)
        },
        HelpItem(name: "Table", syntax: "| A | B |") { c in
            let s = "| Column | Column |\n|--------|--------|\n| Cell   | Cell   |"
            c.insertSnippet(s, select: .of("Column", in: s), block: true)
        },
        HelpItem(name: "Divider line", syntax: "---") { c in
            c.insertSnippet("---\n", block: true)
        },
        HelpItem(name: "Footnote", syntax: "text[^1]  [^1]: note") { $0.insertFootnote() },
    ]),
]

private struct HelpList: View {
    @ObservedObject var controller: DocumentController

    var body: some View {
        List {
            Text("Click an item to insert it at the cursor.")
                .font(.caption).foregroundStyle(.secondary)
            Button("See examples in the Markdown Guide") { GuideWindow.shared.show() }
                .buttonStyle(.link).font(.caption)
            Text("Tip: ⌘-click anything in the preview to jump to it in the source.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(helpSections, id: \.0) { section in
                Section(section.0) {
                    ForEach(section.1) { item in
                        Button { item.apply(controller) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(item.name)
                                    Spacer()
                                    Text(item.shortcut).font(.caption).foregroundStyle(.tertiary)
                                }
                                Text(item.syntax)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }
}
