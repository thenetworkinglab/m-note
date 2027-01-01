// M-Note — Markdown editor and viewer for iPhone and iPad.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import MNoteCore
import SwiftUI
import WebKit

/// The Markdown syntax reminder.
struct GuideView: View {
    @AppStorage("fontSize") private var fontSize = ReaderPage.defaultFontSize
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GuidePage(fontSize: fontSize)
                .ignoresSafeArea(.container, edges: .bottom)
                .background(Color(uiColor: .pageBackground))
                .navigationTitle(MarkdownGuide.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private struct GuidePage: UIViewRepresentable {
    let fontSize: Double

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let web = WKWebView()
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = .pageBackground
        web.loadHTMLString(ReaderPage.html(body: Markdown.html(MarkdownGuide.text), fontSize: fontSize, margins: .init()), baseURL: nil)
        return web
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard action.navigationType == .linkActivated, let url = action.request.url else { decisionHandler(.allow); return }
            decisionHandler(.cancel)
            if url.scheme == "https" { UIApplication.shared.open(url) }
        }
    }
}
