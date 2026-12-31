// M-Note — Markdown reader for iPhone.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import MNoteCore
import SwiftUI
import WebKit

/// One open document: reads and renders the file, and owns the web view showing it.
@MainActor
final class ReaderModel: NSObject, ObservableObject {
    enum Phase: Equatable { case loading, ready, failed(String) }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var outline: [MarkdownHeading] = []
    @Published private(set) var fileURL: URL?
    /// Source line at the top of the screen.
    private(set) var line = 0.0

    let webView: ReaderWebView

    private weak var library: Library?
    private var documentID: UUID?
    private var access: ScopedAccess?
    private var fragment: String?
    private var html = ""
    private var total = 1
    private var modified: Date?
    private var fontSize = ReaderPage.defaultFontSize
    private var margins = ReaderPage.Margins()
    private var pageLoaded = false
    private var saveTask: Task<Void, Never>?

    override init() {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalMediaLoader(), forURLScheme: ReaderPage.scheme)
        config.userContentController.addUserScript(
            WKUserScript(source: ReaderPage.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        webView = ReaderWebView(frame: .zero, configuration: config)
        super.init()
        config.userContentController.add(WeakScriptHandler(self), name: "mnote")
        webView.navigationDelegate = self
        webView.onMarginsChange = { [weak self] in
            self?.margins = $0
            self?.applyCSS()
        }
        webView.isFindInteractionEnabled = true
        webView.isOpaque = false
        webView.backgroundColor = .pageBackground
        webView.scrollView.backgroundColor = .pageBackground
        // The page's own bottom padding clears the home bar; extra insets would skew scroll positions.
        webView.scrollView.contentInsetAdjustmentBehavior = .never
    }

    // MARK: Loading

    func open(_ id: UUID, fragment: String?, library: Library, fontSize: Double) async {
        guard documentID == nil else { return }   // coming back to a document that is already open
        documentID = id
        self.library = library
        self.fragment = fragment
        self.fontSize = fontSize
        guard let doc = library.document(id) else {
            phase = .failed("This document is no longer in the list.")
            return
        }
        line = doc.line
        do {
            let location = try library.location(of: doc)
            access = ScopedAccess(location.granted)
            fileURL = location.file
            try await read(location.file)
            loadPage()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Picks up changes made elsewhere, such as an edit on the Mac syncing through iCloud.
    func refresh(force: Bool = false) async {
        guard let fileURL, phase == .ready else { return }
        guard force || FileReader.modified(fileURL) != modified else { return }
        do {
            try await read(fileURL)
            run("MNoteReader.update(html, lines)", ["html": html, "lines": total])
        } catch {
            library?.errorMessage = error.localizedDescription
        }
    }

    private func read(_ url: URL) async throws {
        let result = try await Task.detached {
            let text = Markdown.text(from: try FileReader.data(at: url))
            return (Markdown.render(text), ReaderPage.lineCount(text), FileReader.modified(url))
        }.value
        html = result.0.html
        outline = result.0.headings
        total = result.1
        modified = result.2
    }

    private func loadPage() {
        guard let fileURL else { return }
        pageLoaded = false
        webView.loadHTMLString(ReaderPage.html(body: html, fontSize: fontSize, margins: margins), baseURL: ReaderPage.baseURL(for: fileURL))
    }

    // MARK: Actions

    func jump(to heading: MarkdownHeading) {
        line = Double(heading.line)
        run("MNoteReader.go(line, lines)", ["line": line, "lines": total])
        savePosition()
    }

    func setFontSize(_ size: Double) {
        fontSize = size
        applyCSS()
    }

    private func applyCSS() {
        run("MNoteReader.setCSS(css)", ["css": ReaderPage.css(fontSize: fontSize, margins: margins)])
    }

    func find() {
        webView.findInteraction?.presentFindNavigator(showingReplace: false)
    }

    func savePosition() {
        saveTask?.cancel()
        if let documentID, phase == .ready { library?.setLine(line, for: documentID) }
    }

    private func run(_ js: String, _ arguments: [String: Any]) {
        guard pageLoaded else { return }
        webView.callAsyncJavaScript(js, arguments: arguments, in: nil, in: .page)
    }
}

extension ReaderModel: WKNavigationDelegate, WKScriptMessageHandler {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded = true
        applyCSS()   // the phone may have turned while the page was loading
        if let fragment {
            run("MNoteReader.goToID(id, lines)", ["id": fragment, "lines": total])
            self.fragment = nil
        } else {
            run("MNoteReader.go(line, lines)", ["line": line, "lines": total])
        }
        phase = .ready
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loadPage() }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        guard action.navigationType == .linkActivated else {
            // Only our own page may load by itself.
            decisionHandler(url.scheme == ReaderPage.scheme || url.scheme == "about" ? .allow : .cancel)
            return
        }
        decisionHandler(.cancel)
        switch url.scheme?.lowercased() {
        case ReaderPage.scheme:
            let file = URL(fileURLWithPath: url.path)
            if ReaderPage.markdownExtensions.contains(file.pathExtension.lowercased()) {
                library?.openLink(to: file, fragment: url.fragment(percentEncoded: false))
            } else {
                library?.errorMessage = "M-Note can only open Markdown and text files, not “\(file.lastPathComponent)”."
            }
        case "http", "https", "mailto", "tel":
            UIApplication.shared.open(url)
        default:
            break
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let position = body["scrollLine"] as? NSNumber else { return }
        line = position.doubleValue
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.7))
            if !Task.isCancelled { self?.savePosition() }
        }
    }
}

/// Avoids the retain cycle WKUserContentController creates with its handlers.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(c, didReceive: message)
    }
}

extension UIColor {
    /// Matches --bg in PreviewTemplate.css.
    static let pageBackground = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x1e / 255, green: 0x1f / 255, blue: 0x22 / 255, alpha: 1) : .white
    }
}
