// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import AppKit

/// Drives the standard macOS Fonts panel for M-Note's two font settings.
/// Choices go straight into Preferences, so every open window updates live.
@MainActor
final class FontChooser: NSObject {
    static let shared = FontChooser()

    enum Target { case editor, preview }
    private(set) var target: Target = .editor

    func show(_ t: Target) {
        target = t
        let fm = NSFontManager.shared
        fm.target = self
        fm.action = #selector(changeFont(_:))
        fm.setSelectedFont(currentFont, isMultiple: false)
        let panel = fm.fontPanel(true)
        panel?.title = t == .editor ? "Editor Font" : "Preview Font"
        fm.orderFrontFontPanel(self)
    }

    private var currentFont: NSFont {
        let prefs = Preferences.shared
        switch target {
        case .editor: return Preferences.editorFont(name: prefs.editorFontName, size: prefs.fontSize)
        case .preview: return Preferences.previewFont(name: prefs.previewFontName)
        }
    }

    @objc func changeFont(_ sender: Any?) {
        let prefs = Preferences.shared
        let picked = NSFontManager.shared.convert(currentFont)
        // Hidden system faces (SF Mono / SF Pro) map back to "default".
        let name = picked.fontName.hasPrefix(".") ? "" : picked.fontName
        switch target {
        case .editor:
            if prefs.editorFontName != name { prefs.editorFontName = name }
            let size = min(48, max(9, picked.pointSize.rounded()))
            if prefs.fontSize != Double(size) { prefs.fontSize = Double(size) }
        case .preview:
            if prefs.previewFontName != name { prefs.previewFontName = name }
        }
    }

    /// The preview's size follows View ▸ Bigger/Smaller, so only offer face choices there.
    @objc func validModesForFontPanel(_ fontPanel: NSFontPanel) -> NSFontPanel.ModeMask {
        target == .editor ? [.collection, .face, .size] : [.collection, .face]
    }
}
