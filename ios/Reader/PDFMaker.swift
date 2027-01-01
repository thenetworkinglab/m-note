// M-Note — Markdown editor and viewer for iPhone and iPad.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import MNoteCore
import PDFKit
import WebKit

/// Turns a document into a paged PDF, using a web page of its own that is never shown. Printing
/// would be less work, but on iOS that loses the links and can leave a heading alone at the end
/// of a page.
@MainActor
final class PDFMaker: NSObject, WKNavigationDelegate {
    private let webView: WKWebView
    private var loaded: CheckedContinuation<Void, Never>?

    /// `file` is where the text came from, so that images next to it are found.
    static func pdf(text: String, file: URL) async throws -> Data {
        let mdx = Markdown.isMDX(file)
        let html = await Task.detached(priority: .userInitiated) { Markdown.render(text, mdx: mdx).html }.value
        let maker = PDFMaker()
        await maker.load(html, file: file)
        return try await maker.draw(title: file.deletingPathExtension().lastPathComponent)
    }

    private override init() {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalMediaLoader(), forURLScheme: ReaderPage.scheme)
        webView = WKWebView(frame: CGRect(origin: .zero, size: Self.printable), configuration: config)
        super.init()
        webView.navigationDelegate = self
    }

    private func load(_ html: String, file: URL) async {
        // Slow or missing images must not hold this up for ever.
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            if !Task.isCancelled { self?.finishLoading() }
        }
        var page = PreviewTemplate.livePage(body: html, scheme: ReaderPage.scheme, userCSS: Self.css)
        // Paper is always light. The first match is the page's own style, which comes before any text.
        if let dark = page.range(of: "(prefers-color-scheme: dark)") { page.replaceSubrange(dark, with: "not all") }
        await withCheckedContinuation { continuation in
            loaded = continuation
            webView.loadHTMLString(page, baseURL: ReaderPage.baseURL(for: file))
        }
        timeout.cancel()
        // Paper can't be unfolded, or scrolled sideways.
        _ = try? await webView.callAsyncJavaScript("""
            document.querySelectorAll('details').forEach(d => d.open = true);
            for (const table of document.querySelectorAll('table')) {
              const width = table.getBoundingClientRect().width, room = table.parentElement.clientWidth;
              if (width > room + 1) table.style.zoom = room / width;
            }
            """, arguments: [:], in: nil, contentWorld: .page)
    }

    private func finishLoading() {
        loaded?.resume()
        loaded = nil
    }

    private func draw(title: String) async throws -> Data {
        let cuts = try await webView.callAsyncJavaScript(Self.pageBreaks, arguments: ["pageHeight": Self.printable.height],
                                                         in: nil, contentWorld: .page) as? [Double] ?? []
        var parts: [PDFPage] = [], sources: [PDFDocument] = []   // a page needs its document kept
        for (top, bottom) in zip(cuts, cuts.dropFirst()) {
            let part = WKPDFConfiguration()
            part.rect = CGRect(x: 0, y: top, width: Self.printable.width, height: bottom - top)
            guard let source = PDFDocument(data: try await webView.pdf(configuration: part)), let page = source.page(at: 0) else {
                throw CocoaError(.fileWriteUnknown)
            }
            sources.append(source)
            parts.append(page)
        }
        guard !parts.isEmpty else { throw CocoaError(.fileWriteUnknown) }

        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "M-Note"]
        return UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: Self.paper), format: format).pdfData { context in
            for page in parts {
                context.beginPage()
                let size = page.bounds(for: .mediaBox).size, cg = context.cgContext
                // PDF pages count upwards from the bottom.
                cg.translateBy(x: Self.margin, y: Self.margin + size.height)
                cg.scaleBy(x: 1, y: -1)
                cg.clip(to: CGRect(origin: .zero, size: size))   // the edges of neighbouring pages
                if let drawing = page.pageRef { cg.drawPDFPage(drawing) }
                for link in page.annotations {
                    // Links to other local files would not work, and would give away where they are.
                    guard let url = link.url, ["http", "https", "mailto", "tel"].contains(url.scheme?.lowercased()) else { continue }
                    context.setURL(url, for: link.bounds.applying(cg.userSpaceToDeviceSpaceTransform))
                }
            }
        }
    }

    /// US Letter where that is what printers hold, otherwise A4; in points.
    private static let paper: CGSize = {
        let letter: Set = ["US", "CA", "MX", "BZ", "CL", "CO", "CR", "GT", "NI", "PA", "PH", "PR", "SV", "VE"]
        return letter.contains(Locale.current.region?.identifier ?? "") ? CGSize(width: 612, height: 792) : CGSize(width: 595, height: 842)
    }()
    private static let margin = 50.0
    private static let printable = CGSize(width: paper.width - 2 * margin, height: paper.height - 2 * margin)

    private static let css = """
    :root { color-scheme: light; }
    body { font-size: 11px; line-height: 1.5; }
    #content { max-width: none; padding: 0; }
    img, video { max-height: \(Int(printable.height))px; }
    pre { overflow: hidden; }
    pre code { white-space: pre-wrap; overflow-wrap: anywhere; }
    .table-wrap { overflow: visible; }
    th, td { padding: 4px 8px; min-width: 5em; overflow-wrap: anywhere; }
    a, code { overflow-wrap: anywhere; }
    """

    /// Finds where each page starts, and the end of the last one.
    private static let pageBreaks = """
    const root = document.getElementById('content');
    const keep = [];   // [top, bottom] of everything a page must not end inside
    const text = document.createTreeWalker(root, NodeFilter.SHOW_TEXT), range = document.createRange();
    while (text.nextNode()) {
      if (!text.currentNode.data.trim()) continue;
      range.selectNodeContents(text.currentNode);
      for (const r of range.getClientRects()) keep.push([r.top, r.bottom]);
    }
    for (const el of root.querySelectorAll('img, video, tr, pre, blockquote, .callout, .table-wrap, h1, h2, h3, h4, h5, h6')) {
      const r = el.getBoundingClientRect(), next = el.nextElementSibling;
      if (/^H[1-6]$/.test(el.tagName)) {
        // A heading stays with the first lines of what follows it.
        keep.push([r.top, next ? next.getBoundingClientRect().top + 30 : r.bottom]);
      } else if (r.height <= (/^(IMG|VIDEO|TR)$/.test(el.tagName) ? pageHeight : pageHeight / 2)) {
        keep.push([r.top, r.bottom]);
      }
    }
    keep.sort((a, b) => a[0] - b[0]);
    const end = Math.ceil(root.getBoundingClientRect().bottom), cuts = [0];
    let first = 0;
    for (let start = 0; start < end;) {
      let cut = start + pageHeight;
      if (cut >= end) { cuts.push(end); break; }
      while (first < keep.length && keep[first][0] <= start + 1) first++;
      let last = first;
      while (last < keep.length && keep[last][0] < cut) last++;
      // Moving the end up can put it inside something else, so go on until it is clear of everything.
      for (let moved = true; moved;) {
        moved = false;
        for (let i = last - 1; i >= first; i--) {
          if (keep[i][0] < cut && keep[i][1] > cut + 1) { cut = keep[i][0]; moved = true; }
        }
      }
      start = Math.max(Math.floor(cut), start + 1);
      cuts.push(start);
    }
    return cuts;
    """

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finishLoading() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finishLoading() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finishLoading() }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finishLoading() }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let scheme = action.request.url?.scheme
        decisionHandler(scheme == ReaderPage.scheme || scheme == "about" ? .allow : .cancel)
    }
}
