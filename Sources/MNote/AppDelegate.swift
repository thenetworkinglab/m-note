// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import AppKit

/// SwiftUI's DocumentGroup always creates a blank document during launch, even when the app
/// was launched to open a file (e.g. a double-click in Finder). Close that blank document in
/// that case, so only the requested file appears. A normal launch keeps its blank document.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Remember the size of document windows as the user resizes them.
        NotificationCenter.default.addObserver(self, selector: #selector(windowDidResize(_:)),
                                               name: NSWindow.didResizeNotification, object: nil)
        let isDefaultLaunch = (notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool) ?? true
        log("didFinishLaunching isDefault=\(isDefaultLaunch) docs=\(docs())")
        guard !isDefaultLaunch else { return }
        for doc in NSDocumentController.shared.documents
        where doc.fileURL == nil && doc.autosavedContentsFileURL == nil && !doc.isDocumentEdited {
            doc.close()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            self.log("+1s docs=\(self.docs()) windows=\(NSApp.windows.filter(\.isVisible).map(\.title))")
        }
    }

    @MainActor @objc private func windowDidResize(_ note: Notification) {
        guard let w = note.object as? NSWindow, w.isVisible, !w.isMiniaturized,
              !w.styleMask.contains(.fullScreen),
              NSDocumentController.shared.document(for: w) != nil else { return }
        let size = w.contentRect(forFrameRect: w.frame).size
        if size != Preferences.windowSize { Preferences.windowSize = size }
    }

    // MARK: debug (MNOTE_LOG_WINDOWS=<file>)

    private func docs() -> [String] {
        NSDocumentController.shared.documents.map { $0.fileURL?.lastPathComponent ?? "untitled" }
    }

    private func log(_ s: String) {
        guard let path = ProcessInfo.processInfo.environment["MNOTE_LOG_WINDOWS"] else { return }
        let line = "\(s)\n"
        if let h = FileHandle(forWritingAtPath: path + ".events") {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); h.closeFile()
        } else {
            try? line.write(toFile: path + ".events", atomically: false, encoding: .utf8)
        }
    }
}
