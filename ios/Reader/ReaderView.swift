// M-Note — Markdown editor and viewer for iPhone and iPad.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import MNoteCore
import SwiftUI
import WebKit

struct ReaderView: View {
    let documentID: UUID
    let fragment: String?

    @EnvironmentObject private var library: Library
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("fontSize") private var fontSize = ReaderPage.defaultFontSize
    @StateObject private var model = ReaderModel()
    @State private var showOutline = false
    @State private var showGuide = false
    @AppStorage("previewWhileEditing") private var previewWhileEditing = true
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        ZStack {
            Color(uiColor: .pageBackground).ignoresSafeArea()
            panes
                // Text runs under the home bar; ReaderWebView works out the side margins.
                .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
                .opacity(model.phase == .ready ? 1 : 0)
            switch model.phase {
            case .loading: ProgressView()
            case .failed(let why):
                ContentUnavailableView("Can't open this file", systemImage: "doc.questionmark", description: Text(why))
            case .ready: EmptyView()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(model.editing ? "Done" : "Edit", systemImage: model.editing ? "checkmark" : "pencil") {
                    model.setEditing(!model.editing)
                }
                .keyboardShortcut("e")
                .disabled(model.phase != .ready || !model.canEdit)
                Button("Outline", systemImage: "list.bullet") { showOutline = true }
                    .disabled(model.outline.isEmpty)
                if width == .regular { shareMenu.disabled(model.phase != .ready) }
                Menu("More", systemImage: "ellipsis.circle") {
                    if !model.canEdit {
                        Text("This file uses an older text encoding, so M-Note can only show it.")
                    }
                    Button("Find", systemImage: "magnifyingglass") { model.find() }
                    if roomForBoth {
                        Toggle("Preview While Editing", systemImage: "rectangle.split.2x1", isOn: $previewWhileEditing)
                    }
                    ControlGroup("Text Size") {
                        Button("Smaller", systemImage: "textformat.size.smaller") { resize(by: -1) }
                            .disabled(fontSize <= ReaderPage.fontSizes.lowerBound)
                        Button("Larger", systemImage: "textformat.size.larger") { resize(by: 1) }
                            .disabled(fontSize >= ReaderPage.fontSizes.upperBound)
                    }
                    .menuActionDismissBehavior(.disabled)
                    Button("Reload", systemImage: "arrow.clockwise") { Task { await model.refresh(force: true) } }
                    if width != .regular { shareMenu }
                    Button("Markdown Guide", systemImage: "questionmark.circle") { showGuide = true }
                }
                .disabled(model.phase != .ready)
            }
        }
        .sheet(isPresented: $showOutline) {
            OutlineSheet(headings: model.outline, line: model.line) { model.jump(to: $0) }
        }
        .sheet(isPresented: $showGuide) { GuideView() }
        .alert("Not Saved", isPresented: Binding(get: { model.saveProblem != nil }, set: { _ in }),
               presenting: model.saveProblem) { problem in
            switch problem {
            case .changedElsewhere:
                Button("Keep My Version") { model.keepMine() }
                Button("Use the Other Version", role: .destructive) { model.useTheirs() }
                Button("Not Now", role: .cancel) { model.saveProblem = nil }
            case .missing:
                Button("Save It Again") { model.keepMine() }
                Button("Not Now", role: .cancel) { model.saveProblem = nil }
            case .failed:
                Button("OK", role: .cancel) { model.saveProblem = nil }
            }
        } message: { problem in
            switch problem {
            case .changedElsewhere: Text("This file was changed somewhere else while you were editing it here.")
            case .missing: Text("This file was moved or deleted while you were editing it.")
            case .failed(let why): Text(why)
            }
        }
        .onAppear { model.appeared() }
        .onChange(of: showsBoth, initial: true) { model.split = showsBoth }
        .task { await model.open(documentID, fragment: fragment, library: library, fontSize: fontSize) }
        .onChange(of: fontSize) { model.setFontSize(fontSize) }
        .onChange(of: scenePhase) {
            switch scenePhase {
            case .active: Task { await model.refresh() }
            case .background: model.enteredBackground()
            default: Task { await model.save() }
            }
        }
        .onDisappear { model.disappeared() }
    }

    /// Room for the source and the page side by side: an iPad, or a large unfolded phone.
    private var roomForBoth: Bool { width == .regular && height == .regular }
    private var showsBoth: Bool { roomForBoth && previewWhileEditing }

    /// The page always stays in place, so it keeps its position; the editor covers all or half of it.
    private var panes: some View {
        GeometryReader { geo in
            let editorWidth = showsBoth ? (geo.size.width / 2).rounded() : geo.size.width
            ZStack(alignment: .topLeading) {
                WebView(webView: model.webView)
                    .padding(.leading, model.editing && showsBoth ? editorWidth : 0)
                    .accessibilityHidden(model.editing && !showsBoth)
                if model.editing {
                    EditorView(editor: model.editor)
                        .overlay(alignment: .trailing) { if showsBoth { Color(uiColor: .separator).frame(width: 1) } }
                        .frame(width: editorWidth)
                }
            }
        }
    }

    private var shareMenu: some View {
        Menu("Share", systemImage: "square.and.arrow.up") { ShareButtons { model.share($0) } }
    }

    private var title: String {
        ((library.document(documentID)?.name ?? "") as NSString).deletingPathExtension
    }

    private func resize(by step: Double) {
        fontSize = min(max(fontSize + step, ReaderPage.fontSizes.lowerBound), ReaderPage.fontSizes.upperBound)
    }
}

private struct WebView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

private struct OutlineSheet: View {
    let headings: [MarkdownHeading]
    let line: Double
    let choose: (MarkdownHeading) -> Void
    @Environment(\.dismiss) private var dismiss

    /// The section being read: the last heading at or above the top of the screen.
    private var current: Int? { headings.lastIndex { Double($0.line) <= line + 1 } }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(Array(headings.enumerated()), id: \.offset) { i, h in
                    Button {
                        dismiss()
                        choose(h)
                    } label: {
                        Text(h.title.isEmpty ? "(untitled)" : h.title)
                            .fontWeight(h.level == 1 || i == current ? .semibold : .regular)
                            .foregroundStyle(i == current ? Color.accentColor : h.level <= 2 ? Color.primary : Color.secondary)
                            .padding(.leading, CGFloat(min(h.level, 6) - 1) * 14)
                    }
                }
                .listStyle(.plain)
                .onAppear { if let current { proxy.scrollTo(current, anchor: .center) } }
            }
            .navigationTitle("Outline")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
