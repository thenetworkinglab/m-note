// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import SwiftUI
import AppKit

enum ViewMode: String, CaseIterable, Identifiable {
    case editor, split, preview
    var id: String { rawValue }

    var title: String {
        switch self {
        case .editor: return "Editor"
        case .split: return "Editor & Preview"
        case .preview: return "Preview"
        }
    }

    var symbol: String {
        switch self {
        case .editor: return "square.and.pencil"
        case .split: return "rectangle.split.2x1"
        case .preview: return "doc.richtext"
        }
    }
}

@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let d = UserDefaults.standard

    static let defaultFontSize: Double = 14

    @Published var fontSize: Double { didSet { d.set(fontSize, forKey: "fontSize") } }
    @Published var newDocumentMode: ViewMode { didSet { d.set(newDocumentMode.rawValue, forKey: "newDocumentMode") } }
    @Published var openDocumentMode: ViewMode { didSet { d.set(openDocumentMode.rawValue, forKey: "openDocumentMode") } }
    @Published var syncScroll: Bool { didSet { d.set(syncScroll, forKey: "syncScroll") } }
    @Published var spellCheck: Bool { didSet { d.set(spellCheck, forKey: "spellCheck") } }
    @Published var wordWrap: Bool { didSet { d.set(wordWrap, forKey: "wordWrap") } }
    @Published var lineNumbers: Bool { didSet { d.set(lineNumbers, forKey: "lineNumbers") } }
    @Published var showSidebar: Bool { didSet { d.set(showSidebar, forKey: "showSidebar") } }
    /// PostScript names from the Fonts panel; "" means the built-in default.
    @Published var editorFontName: String { didSet { d.set(editorFontName, forKey: "editorFontName") } }
    @Published var previewFontName: String { didSet { d.set(previewFontName, forKey: "previewFontName") } }

    private init() {
        let fs = d.double(forKey: "fontSize")
        fontSize = fs > 0 ? fs : Self.defaultFontSize
        newDocumentMode = ViewMode(rawValue: d.string(forKey: "newDocumentMode") ?? "") ?? .split
        openDocumentMode = ViewMode(rawValue: d.string(forKey: "openDocumentMode") ?? "") ?? .split
        syncScroll = d.object(forKey: "syncScroll") as? Bool ?? true
        spellCheck = d.object(forKey: "spellCheck") as? Bool ?? false
        wordWrap = d.object(forKey: "wordWrap") as? Bool ?? true
        lineNumbers = d.object(forKey: "lineNumbers") as? Bool ?? false
        showSidebar = d.object(forKey: "showSidebar") as? Bool ?? true
        editorFontName = d.string(forKey: "editorFontName") ?? ""
        previewFontName = d.string(forKey: "previewFontName") ?? ""
    }

    // MARK: Fonts

    static func editorFont(name: String, size: Double) -> NSFont {
        if !name.isEmpty, let f = NSFont(name: name, size: CGFloat(size)) { return f }
        return .monospacedSystemFont(ofSize: CGFloat(size), weight: .regular)
    }

    static func previewFont(name: String, size: Double = 16) -> NSFont {
        if !name.isEmpty, let f = NSFont(name: name, size: CGFloat(size)) { return f }
        return .systemFont(ofSize: CGFloat(size))
    }

    var editorFontLabel: String {
        editorFontName.isEmpty ? "SF Mono (default)" : (Self.editorFont(name: editorFontName, size: 14).displayName ?? editorFontName)
    }

    var previewFontLabel: String {
        previewFontName.isEmpty ? "System (default)" : (Self.previewFont(name: previewFontName).displayName ?? previewFontName)
    }

    /// CSS that applies the chosen preview font (family + weight) to the page body.
    static func previewCSS(fontName name: String) -> String {
        guard !name.isEmpty, let f = NSFont(name: name, size: 16), let family = f.familyName,
              !family.hasPrefix(".") else { return "" }
        let safe = family.filter { $0 != "\"" && $0 != "\\" && $0 != "<" && $0 != ">" }
        let w = NSFontManager.shared.weight(of: f)   // AppKit scale: 5 = regular, 9 = bold
        let cssWeight: Int
        switch w {
        case ...2: cssWeight = 100
        case 3: cssWeight = 200
        case 4: cssWeight = 300
        case 5: cssWeight = 400
        case 6: cssWeight = 500
        case 7, 8: cssWeight = 600
        case 9: cssWeight = 700
        case 10, 11: cssWeight = 800
        default: cssWeight = 900
        }
        let italic = NSFontManager.shared.traits(of: f).contains(.italicFontMask)
        let generic = f.isFixedPitch ? "ui-monospace, monospace" : "-apple-system, sans-serif"
        return "body { font-family: \"\(safe)\", \(generic); font-weight: \(cssWeight);\(italic ? " font-style: italic;" : "") }"
    }

    func resetFonts() {
        editorFontName = ""
        previewFontName = ""
        fontSize = Self.defaultFontSize
    }

    // MARK: Window size

    static let defaultWindowSize = CGSize(width: 1200, height: 780)

    /// Content size of the last document window the user resized; new windows open at it.
    static var windowSize: CGSize {
        get {
            let d = UserDefaults.standard
            let w = d.double(forKey: "windowWidth"), h = d.double(forKey: "windowHeight")
            return w >= 620 && h >= 320 ? CGSize(width: w, height: h) : defaultWindowSize
        }
        set {
            UserDefaults.standard.set(newValue.width.rounded(), forKey: "windowWidth")
            UserDefaults.standard.set(newValue.height.rounded(), forKey: "windowHeight")
            WindowSizeStore.shared.size = newValue
        }
    }

    func bigger() { fontSize = min(48, fontSize + 1) }
    func smaller() { fontSize = max(9, fontSize - 1) }
    func actualSize() { fontSize = Self.defaultFontSize }
}

struct SettingsView: View {
    @ObservedObject var prefs = Preferences.shared

    var body: some View {
        Form {
            Picker("New documents open in:", selection: $prefs.newDocumentMode) {
                ForEach(ViewMode.allCases) { Text($0.title).tag($0) }
            }
            Picker("Existing files open in:", selection: $prefs.openDocumentMode) {
                ForEach(ViewMode.allCases) { Text($0.title).tag($0) }
            }
            LabeledContent("Text size:") {
                HStack {
                    Slider(value: $prefs.fontSize, in: 9...32, step: 1)
                    Text("\(Int(prefs.fontSize)) pt").monospacedDigit().frame(width: 44, alignment: .trailing)
                }
            }
            LabeledContent("Editor font:") {
                HStack {
                    Text(prefs.editorFontLabel).lineLimit(1).truncationMode(.tail)
                    Spacer()
                    Button("Change…") { FontChooser.shared.show(.editor) }
                }
            }
            LabeledContent("Preview font:") {
                HStack {
                    Text(prefs.previewFontLabel).lineLimit(1).truncationMode(.tail)
                    Spacer()
                    Button("Change…") { FontChooser.shared.show(.preview) }
                }
            }
            LabeledContent("") {
                Button("Use Default Fonts") { prefs.resetFonts() }
                    .disabled(prefs.editorFontName.isEmpty && prefs.previewFontName.isEmpty
                              && prefs.fontSize == Preferences.defaultFontSize)
            }
            Toggle("Scroll editor and preview together", isOn: $prefs.syncScroll)
            Toggle("Check spelling while typing", isOn: $prefs.spellCheck)
            Toggle("Wrap long lines", isOn: $prefs.wordWrap)
            Toggle("Show line numbers", isOn: $prefs.lineNumbers)
        }
        .padding(20)
        .frame(width: 460)
    }
}

/// Publishes the remembered window size so the scene's defaultSize stays current.
@MainActor
final class WindowSizeStore: ObservableObject {
    static let shared = WindowSizeStore()
    @Published var size = Preferences.windowSize
}
