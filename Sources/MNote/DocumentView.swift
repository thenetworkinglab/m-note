// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import SwiftUI

struct PaneHost: NSViewRepresentable {
    let controller: DocumentController
    func makeNSView(context: Context) -> NSView { controller.splitView }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct StatusBar: View {
    let stats: DocStats

    var body: some View {
        HStack(spacing: 16) {
            Text("Ln \(stats.line), Col \(stats.column)")
            if stats.selChars > 0 {
                Text("Selected: \(stats.selChars.formatted()) \(stats.selChars == 1 ? "character" : "characters"), \(stats.selWords.formatted()) \(stats.selWords == 1 ? "word" : "words")")
                    .foregroundStyle(.primary)
            }
            Spacer()
            Text("\(stats.words.formatted()) words")
            Text("\(stats.chars.formatted()) characters")
            Text(stats.lines == 1 ? "1 line" : "\(stats.lines.formatted()) lines")
            if stats.words > 0 {
                Text(readingTime)
            }
        }
        .font(.system(size: 11))
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 22)
        .background(.bar)
    }

    private var readingTime: String {
        let minutes = Int((Double(stats.words) / 230).rounded(.up))
        return minutes <= 1 ? "1 min read" : "\(minutes) min read"
    }
}

struct DocumentView: View {
    @ObservedObject var document: MarkdownDocument
    let fileURL: URL?

    @StateObject private var controller = DocumentController()
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        NavigationSplitView(columnVisibility: $controller.sidebarColumns) {
            Sidebar(controller: controller)
                .navigationSplitViewColumnWidth(min: 180, ideal: 230, max: 360)
        } detail: {
            VStack(spacing: 0) {
                PaneHost(controller: controller)
                Divider()
                StatusBar(stats: controller.stats)
            }
        }
        .onChange(of: controller.sidebarColumns) { _, new in Preferences.shared.showSidebar = new != .detailOnly }
        .frame(minWidth: 620, minHeight: 320)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $controller.mode) {
                    ForEach(ViewMode.allCases) { m in
                        Label(m.title, systemImage: m.symbol).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .labelStyle(.iconOnly)
                .help("Editor (⌘1) · Editor & Preview (⌘2) · Preview (⌘3)")
            }
        }
        .onAppear {
            controller.documentUndoManager = undoManager
            controller.fileURL = fileURL
            let prefs = Preferences.shared
            controller.mode = fileURL == nil ? prefs.newDocumentMode : prefs.openDocumentMode
            let doc = document
            controller.onTextChange = { [weak doc] text in doc?.text = text }
            controller.setText(document.text)
            LiveSelfTest.start(controller)
        }
        .onChange(of: undoManager) { _, new in controller.documentUndoManager = new }
        .onChange(of: fileURL) { _, new in controller.fileURL = new }
        .onReceive(document.$text) { text in
            if text != controller.text { controller.setText(text) }
        }
        .focusedSceneValue(\.documentController, controller)
    }
}

struct DocumentControllerKey: FocusedValueKey {
    typealias Value = DocumentController
}

extension FocusedValues {
    var documentController: DocumentController? {
        get { self[DocumentControllerKey.self] }
        set { self[DocumentControllerKey.self] = newValue }
    }
}
