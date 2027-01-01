// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import AppKit
import MNoteCore
import WebKit

/// Help ▸ Markdown Guide: a syntax reminder that can stay open beside a document.
@MainActor
final class GuideWindow: NSObject, WKNavigationDelegate {
    static let shared = GuideWindow()
    private var window: NSWindow?

    func show() {
        if window == nil { window = makeWindow() }
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 520, height: 720))
        web.navigationDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        web.loadHTMLString(PreviewTemplate.livePage(body: Markdown.html(MarkdownGuide.text), scheme: DocumentController.scheme,
                                                    userCSS: "#content { padding: 20px 24px 48px; }"), baseURL: nil)
        let w = NSWindow(contentRect: web.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.title = MarkdownGuide.title
        w.contentView = web
        w.contentMinSize = NSSize(width: 360, height: 300)
        w.isReleasedWhenClosed = false
        w.isRestorable = false
        w.tabbingMode = .disallowed
        w.backgroundColor = .textBackgroundColor
        w.center()
        w.setFrameAutosaveName("MarkdownGuide")
        return w
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard action.navigationType == .linkActivated, let url = action.request.url else { decisionHandler(.allow); return }
        decisionHandler(.cancel)
        if url.scheme == "https" { NSWorkspace.shared.open(url) }
    }
}
