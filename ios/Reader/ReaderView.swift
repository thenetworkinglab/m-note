// M-Note — Markdown reader for iPhone.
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

    var body: some View {
        ZStack {
            Color(uiColor: .pageBackground).ignoresSafeArea()
            WebView(webView: model.webView)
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
                Button("Outline", systemImage: "list.bullet") { showOutline = true }
                    .disabled(model.outline.isEmpty)
                Menu("More", systemImage: "ellipsis.circle") {
                    Button("Find in Page", systemImage: "magnifyingglass") { model.find() }
                    ControlGroup("Text Size") {
                        Button("Smaller", systemImage: "textformat.size.smaller") { resize(by: -1) }
                            .disabled(fontSize <= ReaderPage.fontSizes.lowerBound)
                        Button("Larger", systemImage: "textformat.size.larger") { resize(by: 1) }
                            .disabled(fontSize >= ReaderPage.fontSizes.upperBound)
                    }
                    .menuActionDismissBehavior(.disabled)
                    Button("Reload", systemImage: "arrow.clockwise") { Task { await model.refresh(force: true) } }
                    if let url = model.fileURL { ShareLink(item: url) }
                }
                .disabled(model.phase != .ready)
            }
        }
        .sheet(isPresented: $showOutline) {
            OutlineSheet(headings: model.outline, line: model.line) { model.jump(to: $0) }
        }
        .task { await model.open(documentID, fragment: fragment, library: library, fontSize: fontSize) }
        .onChange(of: fontSize) { model.setFontSize(fontSize) }
        .onChange(of: scenePhase) {
            if scenePhase == .active { Task { await model.refresh() } } else { model.savePosition() }
        }
        .onDisappear { model.savePosition() }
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
