// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

/// The app was called MarkPad before it became M-Note, so its settings live under the old
/// bundle identifier. Copy them across once, without overwriting anything set since.
enum SettingsMigration {
    static let oldDomain = "io.github.thenetworkinglab.markpad"
    private static let doneKey = "migratedSettingsFromMarkPad"
    private static let keys = [
        "fontSize", "newDocumentMode", "openDocumentMode", "syncScroll", "spellCheck", "wordWrap",
        "lineNumbers", "showSidebar", "editorFontName", "previewFontName", "sidebarTab",
        "windowWidth", "windowHeight",
    ]

    static func run() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: doneKey) else { return }
        d.set(true, forKey: doneKey)
        guard let old = UserDefaults(suiteName: oldDomain) else { return }
        for key in keys where d.object(forKey: key) == nil {
            if let value = old.object(forKey: key) { d.set(value, forKey: key) }
        }
    }
}
