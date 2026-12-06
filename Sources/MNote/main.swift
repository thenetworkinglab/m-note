// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import AppKit

if CommandLine.arguments.contains("--snapshot") {
    MainActor.assumeIsolated { SnapshotRunner.run() }
} else {
    SettingsMigration.run()   // before anything reads Preferences
    // Debug aid: MNOTE_LOG_WINDOWS=<file> writes the visible windows 4 s after launch.
    if let path = ProcessInfo.processInfo.environment["MNOTE_LOG_WINDOWS"] {
        // MNOTE_TEST_RESIZE=WxH: resize the first window (as a user would), then open a new one.
        if let spec = ProcessInfo.processInfo.environment["MNOTE_TEST_RESIZE"]?.split(separator: "x"),
           spec.count == 2, let w = Double(spec[0]), let h = Double(spec[1]) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                if let win = NSApp.windows.first(where: { $0.isVisible && NSDocumentController.shared.document(for: $0) != nil }) {
                    win.setContentSize(NSSize(width: w, height: h))
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { NSDocumentController.shared.newDocument(nil) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            let list = NSApp.windows.filter(\.isVisible).map {
                "\($0.title) [\(type(of: $0))] frame=\($0.frame) content=\($0.contentRect(forFrameRect: $0.frame).size)"
            }
            try? list.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
    MNoteApp.main()
}
