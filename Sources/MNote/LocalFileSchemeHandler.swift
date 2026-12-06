// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation
import UniformTypeIdentifiers
import WebKit

/// Serves local images/media referenced by relative paths in the Markdown
/// (e.g. `![](images/foo.png)`) to the preview. Only media types are served.
final class LocalFileSchemeHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        let fileURL = URL(fileURLWithPath: url.path)
        let type = UTType(filenameExtension: fileURL.pathExtension)
        let allowed = type.map { $0.conforms(to: .image) || $0.conforms(to: .audiovisualContent) || $0.conforms(to: .font) } ?? false
        guard allowed, let data = try? Data(contentsOf: fileURL) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let mime = type?.preferredMIMEType ?? "application/octet-stream"
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": mime, "Content-Length": "\(data.count)",
                                                      "Cache-Control": "no-cache"])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
