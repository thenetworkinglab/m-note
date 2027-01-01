// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import SwiftUI

struct MNoteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var windowSize = WindowSizeStore.shared

    var body: some Scene {
        DocumentGroup(newDocument: { MarkdownDocument() }) { file in
            DocumentView(document: file.document, fileURL: file.fileURL)
        }
        .defaultSize(windowSize.size)   // last size the user chose; restored windows keep their own
        .commands { MNoteCommands() }

        Settings { SettingsView() }
    }
}

struct MNoteCommands: Commands {
    @FocusedValue(\.documentController) private var controller
    @ObservedObject private var prefs = Preferences.shared

    var body: some Commands {
        TextEditingCommands()
        SidebarCommands()

        CommandGroup(after: .importExport) {
            Button("Export as HTML…") { controller?.exportHTML() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(controller == nil)
            Button("Export as PDF…") { controller?.exportPDF() }
                .disabled(controller == nil)
        }

        CommandGroup(replacing: .printItem) {
            Button("Print…") { controller?.printDocument() }
                .keyboardShortcut("p")
                .disabled(controller == nil)
        }

        CommandGroup(before: .toolbar) {
            Button("Editor Only") { controller?.mode = .editor }
                .keyboardShortcut("1").disabled(controller == nil)
            Button("Editor and Preview") { controller?.mode = .split }
                .keyboardShortcut("2").disabled(controller == nil)
            Button("Preview Only") { controller?.mode = .preview }
                .keyboardShortcut("3").disabled(controller == nil)
            Divider()
            Button("Bigger") { Preferences.shared.bigger() }.keyboardShortcut("+")
            Button("Smaller") { Preferences.shared.smaller() }.keyboardShortcut("-")
            Button("Actual Size") { Preferences.shared.actualSize() }.keyboardShortcut("0")
            Divider()
            Button("Editor Font…") { FontChooser.shared.show(.editor) }
                .keyboardShortcut("t")
            Button("Preview Font…") { FontChooser.shared.show(.preview) }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Button("Use Default Fonts") { Preferences.shared.resetFonts() }
            Divider()
            Toggle("Show Line Numbers", isOn: $prefs.lineNumbers)
                .keyboardShortcut("l", modifiers: [.command, .control])
            Toggle("Wrap Lines", isOn: $prefs.wordWrap)
                .keyboardShortcut("w", modifiers: [.command, .control])
            Divider()
        }

        CommandGroup(replacing: .help) {
            Button("Markdown Guide") { GuideWindow.shared.show() }
                .keyboardShortcut("?")
        }

        CommandMenu("Format") {
            Button("Bold") { controller?.wrapSelection("**", "**", placeholder: "bold text") }
                .keyboardShortcut("b")
            Button("Italic") { controller?.wrapSelection("*", "*", placeholder: "italic text") }
                .keyboardShortcut("i")
            Button("Strikethrough") { controller?.wrapSelection("~~", "~~", placeholder: "text") }
                .keyboardShortcut("x", modifiers: [.command, .shift])
            Button("Underline") { controller?.wrapSelection("<u>", "</u>", placeholder: "text") }
                .keyboardShortcut("u")
            Button("Inline Code") { controller?.wrapSelection("`", "`", placeholder: "code") }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            Button("Link") { controller?.insertLink() }
                .keyboardShortcut("k")
            Divider()
            Button("Heading 1") { controller?.setLinePrefix("# ") }.keyboardShortcut("1", modifiers: [.command, .option])
            Button("Heading 2") { controller?.setLinePrefix("## ") }.keyboardShortcut("2", modifiers: [.command, .option])
            Button("Heading 3") { controller?.setLinePrefix("### ") }.keyboardShortcut("3", modifiers: [.command, .option])
            Divider()
            Button("Bulleted List") { controller?.setLinePrefix("- ") }.keyboardShortcut("l", modifiers: [.command, .option])
            Button("Task List") { controller?.setLinePrefix("- [ ] ") }.keyboardShortcut("t", modifiers: [.command, .option])
            Button("Quote") { controller?.setLinePrefix("> ") }.keyboardShortcut("'", modifiers: [.command])
        }
    }
}
