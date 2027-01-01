// M-Note — Markdown editor and viewer for iPhone and iPad.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation
import UniformTypeIdentifiers
import WebKit

/// Serves images and media that sit next to the Markdown file. Reads happen off the main
/// thread, because a file in iCloud Drive may have to download first.
final class LocalMediaLoader: NSObject, WKURLSchemeHandler {
    private var active = Set<ObjectIdentifier>()   // main thread only

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        let file = URL(fileURLWithPath: url.path)
        let type = UTType(filenameExtension: file.pathExtension)
        guard let type, type.conforms(to: .image) || type.conforms(to: .audiovisualContent) || type.conforms(to: .font) else {
            task.didFailWithError(URLError(.noPermissionsToReadFile))
            return
        }
        let id = ObjectIdentifier(task)
        active.insert(id)
        DispatchQueue.global(qos: .userInitiated).async {
            let data = try? FileReader.data(at: file)
            DispatchQueue.main.async {
                // WebKit raises an exception if a stopped task is answered.
                guard self.active.remove(id) != nil else { return }
                guard let data else {
                    task.didFailWithError(URLError(.fileDoesNotExist))
                    return
                }
                let mime = type.preferredMIMEType ?? "application/octet-stream"
                task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                                headerFields: ["Content-Type": mime, "Content-Length": "\(data.count)",
                                                               "Cache-Control": "no-cache"])!)
                task.didReceive(data)
                task.didFinish()
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        active.remove(ObjectIdentifier(task))
    }
}
