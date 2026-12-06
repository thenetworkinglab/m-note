// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import MNoteCore

struct DocStats: Equatable {
    var words = 0
    var chars = 0
    var lines = 1
    var line = 1
    var column = 1
    var selChars = 0
    var selWords = 0

    static func compute(_ text: String) -> DocStats {
        var s = DocStats()
        var inWord = false
        var lines = 1
        for u in text.unicodeScalars {
            if u == "\n" { lines += 1 }
            let isSpace = u.properties.isWhitespace
            let wordy = u.properties.isAlphabetic || u.properties.numericType != nil
            if wordy && !inWord { s.words += 1 }
            if wordy { inWord = true } else if isSpace || (u != "'" && u != "’" && u != "-") { inWord = false }
        }
        s.chars = text.count
        s.lines = lines
        return s
    }
}

/// Split view that applies an initial 50/50 split once it has a real size.
final class PaneSplitView: NSSplitView {
    /// Editor share of the width, remembered across mode switches (and divider drags).
    var editorFraction: CGFloat = 0.5
    /// Set when entering split mode before the view has a usable width.
    var pendingSplit = true

    var bothVisible: Bool {
        arrangedSubviews.count == 2 && !arrangedSubviews[0].isHidden && !arrangedSubviews[1].isHidden
    }

    /// Put the divider straight at the remembered fraction. Going through adjustSubviews()
    /// first would briefly place it proportionally to the hidden pane's stale width,
    /// leaving a ghost divider line in the editor.
    func applySplit() {
        guard bothVisible else { return }
        let usable = bounds.width - dividerThickness
        guard usable > 0 else { pendingSplit = true; return }
        pendingSplit = false
        setPosition((usable * editorFraction).rounded(), ofDividerAt: 0)
    }

    /// Call while both panes are visible (e.g. before leaving split mode).
    func rememberSplit() {
        let usable = bounds.width - dividerThickness
        guard bothVisible, usable > 0 else { return }
        editorFraction = min(max(arrangedSubviews[0].frame.width / usable, 0.15), 0.85)
    }

    // Position the panes *before* super.layout(): NSSplitView places its divider layer
    // during layout, so moving the divider afterwards leaves a stale line on screen.
    override func layout() {
        if pendingSplit { applySplit() }
        super.layout()
    }
}

/// Avoids the retain cycle WKUserContentController creates with its handlers.
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(c, didReceive: message)
    }
}

/// Owns the editor (NSTextView) and preview (WKWebView) for one document window.
@MainActor
final class DocumentController: NSObject, ObservableObject {
    static let scheme = "mnote-file"

    @Published var mode: ViewMode = .split { didSet { applyMode(from: oldValue) } }
    @Published private(set) var stats = DocStats()
    @Published private(set) var outline: [MarkdownHeading] = []
    /// Per-window sidebar visibility (new windows start with the last choice).
    @Published var sidebarColumns: NavigationSplitViewVisibility = Preferences.shared.showSidebar ? .all : .detailOnly

    let splitView = PaneSplitView()
    let editorScroll = NSScrollView()
    let textView: NSTextView
    private(set) var ruler: LineNumberRuler!
    let webView: WKWebView

    var onTextChange: ((String) -> Void)?
    weak var documentUndoManager: UndoManager?
    var fileURL: URL? {
        didSet {
            if oldValue?.deletingLastPathComponent() != fileURL?.deletingLastPathComponent() { reloadPage() }
        }
    }

    private let highlighter: EditorHighlighter
    private var renderTask: Task<Void, Never>?
    private var pageLoaded = false
    private var pendingHTML: String?
    private var lastHTML = ""
    private var lineStarts: [Int] = [0]
    private var applyingExternalText = false
    private var followingPreview = false
    private var cancellables = Set<AnyCancellable>()
    private var printObserver: PrintCompletion?

    override init() {
        let prefs = Preferences.shared
        highlighter = EditorHighlighter(font: Preferences.editorFont(name: prefs.editorFontName, size: prefs.fontSize))

        // Editor (TextKit 1 for predictable layout + fast highlighting)
        textView = NSTextView(usingTextLayoutManager: false)

        // Preview
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalFileSchemeHandler(), forURLScheme: Self.scheme)
        config.userContentController = WKUserContentController()
        webView = WKWebView(frame: .zero, configuration: config)

        super.init()

        setUpEditor()
        config.userContentController.add(WeakScriptHandler(self), name: "mnote")
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = true

        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.addArrangedSubview(editorScroll)
        splitView.addArrangedSubview(webView)
        splitView.setHoldingPriority(.defaultLow, forSubviewAt: 0)
        splitView.setHoldingPriority(.defaultLow, forSubviewAt: 1)

        // @Published sinks fire before the property changes, so use the delivered value.
        prefs.$fontSize.dropFirst().sink { [weak self] size in
            self?.applyEditorFont(name: prefs.editorFontName, size: size)
        }.store(in: &cancellables)
        prefs.$editorFontName.dropFirst().sink { [weak self] name in
            self?.applyEditorFont(name: name, size: prefs.fontSize)
        }.store(in: &cancellables)
        prefs.$previewFontName.dropFirst().sink { [weak self] name in
            self?.applyPreviewFont(name)
        }.store(in: &cancellables)
        prefs.$spellCheck.sink { [weak self] on in self?.textView.isContinuousSpellCheckingEnabled = on }.store(in: &cancellables)
        prefs.$wordWrap.sink { [weak self] on in self?.applyWordWrap(on) }.store(in: &cancellables)
        prefs.$lineNumbers.sink { [weak self] on in self?.setLineNumbers(on) }.store(in: &cancellables)

        applyMode()
        reloadPage()
    }

    private func setUpEditor() {
        let tv = textView
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainerInset = NSSize(width: 14, height: 14)
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.drawsBackground = true
        tv.backgroundColor = .textBackgroundColor
        tv.insertionPointColor = .controlAccentColor
        tv.usesFontPanel = false   // the Fonts panel talks to FontChooser instead
        tv.font = highlighter.font
        tv.typingAttributes = highlighter.baseAttributes
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 2
        tv.defaultParagraphStyle = para
        tv.delegate = self
        tv.textStorage?.delegate = self

        editorScroll.documentView = tv
        editorScroll.hasVerticalScroller = true
        editorScroll.hasHorizontalScroller = false
        editorScroll.autohidesScrollers = true
        editorScroll.borderType = .noBorder
        editorScroll.drawsBackground = true
        editorScroll.backgroundColor = .textBackgroundColor
        editorScroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(editorScrolled),
                                               name: NSView.boundsDidChangeNotification,
                                               object: editorScroll.contentView)

        ruler = LineNumberRuler(scrollView: editorScroll, textView: tv)
        ruler.font = .monospacedDigitSystemFont(ofSize: rulerFontSize(Preferences.shared.fontSize), weight: .regular)
        editorScroll.verticalRulerView = ruler
        editorScroll.hasVerticalRuler = true
        editorScroll.rulersVisible = Preferences.shared.lineNumbers
    }

    private func setLineNumbers(_ on: Bool) {
        guard editorScroll.rulersVisible != on else { return }
        // Toggling the gutter changes the clip view's insets; keep the text where it was.
        let clip = editorScroll.contentView
        let y = clip.bounds.minY
        editorScroll.rulersVisible = on
        editorScroll.tile()
        clip.scroll(to: NSPoint(x: -clip.contentInsets.left, y: y))
        editorScroll.reflectScrolledClipView(clip)
    }

    private func rulerFontSize(_ editorSize: Double) -> CGFloat { CGFloat(max(9, editorSize * 0.8)) }

    private func applyWordWrap(_ wrap: Bool) {
        let tv = textView
        guard let tc = tv.textContainer else { return }
        let inset = tv.textContainerInset.width
        if wrap {
            editorScroll.hasHorizontalScroller = false
            tv.isHorizontallyResizable = false
            tv.autoresizingMask = [.width]
            tc.widthTracksTextView = true
            // The line-number gutter floats over the clip view as a content inset.
            editorScroll.tile()
            let clip = editorScroll.contentView
            let w = clip.bounds.width - clip.contentInsets.left - clip.contentInsets.right
            tv.setFrameSize(NSSize(width: w, height: tv.frame.height))
            tc.containerSize = NSSize(width: max(0, w - 2 * inset), height: .greatestFiniteMagnitude)
            clip.scroll(to: NSPoint(x: -clip.contentInsets.left, y: clip.bounds.minY))
            editorScroll.reflectScrolledClipView(clip)
        } else {
            editorScroll.hasHorizontalScroller = true
            tc.widthTracksTextView = false
            tc.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
            tv.isHorizontallyResizable = true
            tv.autoresizingMask = []
            let clip = editorScroll.contentView
            tv.minSize = NSSize(width: clip.bounds.width - clip.contentInsets.left - clip.contentInsets.right,
                                height: tv.minSize.height)
        }
        tv.layoutManager?.ensureLayout(for: tc)
        tv.sizeToFit()
        tv.needsDisplay = true
        ruler?.needsDisplay = true
    }

    // MARK: - Text

    var text: String { textView.string }

    /// Replace the whole text (initial load or an external change such as Revert).
    func setText(_ text: String) {
        applyingExternalText = true
        let sel = textView.selectedRange()
        textView.string = text
        if let ts = textView.textStorage { highlighter.highlight(ts, edited: nil) }
        let len = (text as NSString).length
        textView.setSelectedRange(NSRange(location: min(sel.location, len), length: 0))
        applyingExternalText = false
        textUpdated(immediate: true)
    }

    private func textUpdated(immediate: Bool = false) {
        recomputeLineStarts()
        updateCursorStats()
        scheduleRender(immediate: immediate)
    }

    private func recomputeLineStarts() {
        var starts = [0]
        var idx = 0
        for u in textView.string.utf16 {
            idx += 1
            if u == 10 { starts.append(idx) }
        }
        lineStarts = starts
        ruler?.lineStarts = starts
    }

    private func lineIndex(forUTF16 offset: Int) -> Int {
        var lo = 0, hi = lineStarts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lineStarts[mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    private func updateCursorStats() {
        let loc = textView.selectedRange().location
        let line = lineIndex(forUTF16: loc)
        var s = stats
        s.line = line + 1
        s.column = loc - lineStarts[line] + 1
        let ns = textView.string as NSString
        let ranges = textView.selectedRanges.map(\.rangeValue).filter { $0.length > 0 && NSMaxRange($0) <= ns.length }
        if ranges.isEmpty {
            s.selChars = 0; s.selWords = 0
        } else {
            let selected = ranges.map { ns.substring(with: $0) }.joined(separator: "\n")
            s.selChars = selected.count
            s.selWords = DocStats.compute(selected).words
        }
        if s != stats { stats = s }
    }

    private func scheduleRender(immediate: Bool) {
        renderTask?.cancel()
        let source = textView.string
        renderTask = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(nanoseconds: 90_000_000)
                if Task.isCancelled { return }
            }
            let (rendering, counts) = await Task.detached(priority: .userInitiated) {
                (Markdown.render(source), DocStats.compute(source))
            }.value
            let html = rendering.html
            if Task.isCancelled { return }
            guard let self else { return }
            var s = self.stats
            s.words = counts.words; s.chars = counts.chars; s.lines = counts.lines
            self.stats = s
            if self.outline != rendering.headings { self.outline = rendering.headings }
            self.push(html)
        }
    }

    private func push(_ html: String) {
        lastHTML = html
        guard pageLoaded else { pendingHTML = html; return }
        pendingHTML = nil
        let js = "MNote.update(\(Self.jsString(html)), \(lineStarts.count));"
        webView.evaluateJavaScript(js) { [weak self] _, _ in
            Task { @MainActor in self?.syncScroll() }
        }
    }

    static func jsString(_ s: String) -> String {
        guard let data = try? JSONEncoder().encode(s), let str = String(data: data, encoding: .utf8) else { return "\"\"" }
        return str
    }

    // MARK: - Preview page

    private var baseURL: URL {
        let dir = fileURL?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser
        var comps = URLComponents()
        comps.scheme = Self.scheme
        comps.host = ""
        comps.path = dir.path.hasSuffix("/") ? dir.path : dir.path + "/"
        return comps.url ?? URL(string: "\(Self.scheme):///")!
    }

    func reloadPage() {
        pageLoaded = false
        pendingHTML = nil
        webView.loadHTMLString(PreviewTemplate.livePage(body: lastHTML, scheme: Self.scheme,
                                                           userCSS: Preferences.previewCSS(fontName: Preferences.shared.previewFontName)), baseURL: baseURL)
    }

    // MARK: - Mode, font

    private func applyMode(from old: ViewMode? = nil) {
        let showEditor = mode != .preview
        let showPreview = mode != .editor
        // Keep the reading position across mode switches. Read it from the pane the user was
        // looking at *before* the layout changes (the preview reflows at a new width).
        let total = lineStarts.count
        if old == .preview, showEditor, pageLoaded {
            // Queued ahead of the resize, so this measures the full-width preview.
            webView.evaluateJavaScript("MNote.topLine(\(total));") { [weak self] r, _ in
                Task { @MainActor in
                    guard let self, self.mode != .preview, let pos = (r as? NSNumber)?.doubleValue else { return }
                    self.scrollEditor(toLine: pos, moveCaret: true)
                    self.syncScroll()
                }
            }
        }
        // Editor was on screen before: remember its top line (it re-wraps if its width changes).
        let editorTop: Double? = (old != nil && old != .preview && old != mode) ? topVisibleLine().0 : nil
        splitView.rememberSplit()
        editorScroll.isHidden = !showEditor
        webView.isHidden = !showPreview
        if showEditor && showPreview {
            splitView.applySplit()
        } else {
            splitView.adjustSubviews()
        }
        // Let NSSplitView re-place (or hide) its divider layer for the new pane frames.
        splitView.needsLayout = true
        splitView.layoutSubtreeIfNeeded()
        if showEditor, let w = splitView.window, w.firstResponder === webView || w.firstResponder === w {
            w.makeFirstResponder(textView)
        }
        if let editorTop {
            if showEditor {
                scrollEditor(toLine: editorTop)   // also re-syncs the preview in split mode
                syncScroll()
            } else if pageLoaded {
                webView.evaluateJavaScript("MNote.scrollToLine(\(editorTop), \(total));", completionHandler: nil)
            }
        } else if old != .preview {
            syncScroll()
        }
    }

    /// Scroll the editor so a (fractional) source line is at the top: the inverse of topVisibleLine().
    /// With moveCaret, an off-screen caret moves to that line so typing doesn't jump back.
    private func scrollEditor(toLine pos: Double, moveCaret: Bool = false) {
        guard let lm = textView.layoutManager, let tc = textView.textContainer else { return }
        let total = lineStarts.count
        let length = (textView.string as NSString).length
        lm.ensureLayout(for: tc)
        let clip = editorScroll.contentView
        let maxY = max(0, textView.frame.height - clip.bounds.height)
        let line = max(0, min(Int(pos), total - 1))
        func rect(_ ch: Int) -> NSRect {
            ch < length ? lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: ch), effectiveRange: nil)
                        : lm.extraLineFragmentRect
        }
        var y: CGFloat
        if pos <= 0 {
            y = 0
        } else if pos >= Double(total) {
            y = maxY
        } else {
            let endChar = (line + 1 < total ? lineStarts[line + 1] : length) - 1
            let top = rect(lineStarts[line]).minY
            let bottom = rect(max(lineStarts[line], endChar)).maxY
            y = top + (bottom - top) * CGFloat(pos - Double(line)) + textView.textContainerOrigin.y
        }
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(max(0, y), maxY)))
        editorScroll.reflectScrolledClipView(clip)
        if moveCaret {
            let caret = textView.selectedRange()
            let visible = textView.visibleRect
            let caretY = rect(caret.location).midY + textView.textContainerOrigin.y
            if caretY < visible.minY || caretY > visible.maxY {
                // first line that starts inside the view
                var l = line
                while l + 1 < total, rect(lineStarts[l]).minY + textView.textContainerOrigin.y < visible.minY - 1 { l += 1 }
                textView.setSelectedRange(NSRange(location: lineStarts[l], length: 0))
            }
        }
    }

    private func applyEditorFont(name: String, size: Double) {
        highlighter.setFont(Preferences.editorFont(name: name, size: size))
        textView.font = highlighter.font
        textView.typingAttributes = highlighter.baseAttributes
        if let ts = textView.textStorage { highlighter.highlight(ts, edited: nil) }
        webView.pageZoom = size / Preferences.defaultFontSize
        ruler?.font = .monospacedDigitSystemFont(ofSize: rulerFontSize(size), weight: .regular)
        ruler?.needsDisplay = true
    }

    private func applyPreviewFont(_ name: String) {
        let css = Preferences.previewCSS(fontName: name)
        guard pageLoaded else { return }
        webView.evaluateJavaScript("document.getElementById('mp-user').textContent = \(Self.jsString(css));") { [weak self] _, _ in
            Task { @MainActor in self?.syncScroll() }
        }
    }

    // MARK: - Scroll sync

    @objc private func editorScrolled() {
        ruler?.needsDisplay = true
        guard !followingPreview else { return }
        syncScroll()
    }

    /// The user scrolled the preview: bring the source to the same place (split view only).
    private func previewScrolled(toLine pos: Double) {
        guard mode == .split, Preferences.shared.syncScroll, pos.isFinite else { return }
        followingPreview = true
        scrollEditor(toLine: pos)
        followingPreview = false
    }

    func syncScroll() {
        guard mode == .split, pageLoaded, Preferences.shared.syncScroll else { return }
        let (line, total) = topVisibleLine()
        webView.evaluateJavaScript("MNote.scrollToLine(\(line), \(total));", completionHandler: nil)
    }

    func topVisibleLine() -> (Double, Int) {
        let total = lineStarts.count
        guard let lm = textView.layoutManager, let tc = textView.textContainer else { return (0, total) }
        let visible = editorScroll.contentView.bounds
        if visible.minY <= 1 { return (0, total) }
        if visible.maxY >= textView.frame.height - 2 { return (Double(total), total) }
        let y = visible.minY - textView.textContainerOrigin.y
        let glyph = lm.glyphIndex(for: NSPoint(x: 0, y: y), in: tc)
        let charIndex = lm.characterIndexForGlyph(at: glyph)
        let line = lineIndex(forUTF16: charIndex)
        // fraction through this source line (it may wrap over several fragments)
        let startG = lm.glyphIndexForCharacter(at: lineStarts[line])
        let endChar = (line + 1 < total ? lineStarts[line + 1] : (textView.string as NSString).length) - 1
        let endG = lm.glyphIndexForCharacter(at: max(lineStarts[line], endChar))
        let top = lm.lineFragmentRect(forGlyphAt: startG, effectiveRange: nil).minY
        let bottom = lm.lineFragmentRect(forGlyphAt: endG, effectiveRange: nil).maxY
        let frac = bottom > top ? max(0, min(1, (y - top) / (bottom - top))) : 0
        return (Double(line) + frac, total)
    }

    // MARK: - Editing helpers

    /// Undoable replacement through the text view.
    func replace(_ range: NSRange, with s: String, select: NSRange? = nil) {
        guard textView.shouldChangeText(in: range, replacementString: s) else { return }
        textView.textStorage?.replaceCharacters(in: range, with: s)
        textView.didChangeText()
        if let select { textView.setSelectedRange(select) }
    }

    func toggleTask(line: Int) {
        guard line >= 0, line < lineStarts.count else { return }
        let ns = textView.string as NSString
        let lineRange = ns.lineRange(for: NSRange(location: lineStarts[line], length: 0))
        let lineStr = ns.substring(with: lineRange)
        let re = try! NSRegularExpression(pattern: #"^\s*(?:>\s*)*(?:[-+*]|\d+[.)])\s+(\[[ xX]\])"#)
        guard let m = re.firstMatch(in: lineStr, range: NSRange(location: 0, length: (lineStr as NSString).length)) else { return }
        let box = m.range(at: 1)
        let mark = NSRange(location: lineRange.location + box.location + 1, length: 1)
        let current = ns.substring(with: mark)
        replace(mark, with: current == " " ? "x" : " ")
    }

    func wrapSelection(_ prefix: String, _ suffix: String, placeholder: String) {
        let sel = textView.selectedRange()
        let ns = textView.string as NSString
        let selected = ns.substring(with: sel)
        let p = (prefix as NSString).length, s = (suffix as NSString).length
        // Toggle off if the selection is already wrapped.
        if sel.location >= p, NSMaxRange(sel) + s <= ns.length,
           ns.substring(with: NSRange(location: sel.location - p, length: p)) == prefix,
           ns.substring(with: NSRange(location: NSMaxRange(sel), length: s)) == suffix {
            let outer = NSRange(location: sel.location - p, length: sel.length + p + s)
            replace(outer, with: selected, select: NSRange(location: outer.location, length: sel.length))
            return
        }
        let inner = selected.isEmpty ? placeholder : selected
        replace(sel, with: prefix + inner + suffix,
                select: NSRange(location: sel.location + p, length: (inner as NSString).length))
    }

    func insertLink() {
        let sel = textView.selectedRange()
        let selected = (textView.string as NSString).substring(with: sel)
        if selected.hasPrefix("http://") || selected.hasPrefix("https://") {
            let s = "[link text](\(selected))"
            replace(sel, with: s, select: NSRange(location: sel.location + 1, length: 9))
        } else {
            let label = selected.isEmpty ? "link text" : selected
            let s = "[\(label)](https://)"
            let urlLoc = sel.location + (label as NSString).length + 3
            replace(sel, with: s, select: NSRange(location: urlLoc, length: 8))
        }
    }

    /// Set (or toggle off) a heading level / blockquote / list prefix on the selected lines.
    func setLinePrefix(_ prefix: String) {
        let ns = textView.string as NSString
        let lr = ns.lineRange(for: textView.selectedRange())
        let block = ns.substring(with: lr)
        var lines = block.components(separatedBy: "\n")
        let trailingNewline = block.hasSuffix("\n")
        if trailingNewline { lines.removeLast() }
        let strip = try! NSRegularExpression(pattern: #"^(#{1,6}\s+|>\s?|[-*+]\s+\[[ xX]\]\s+|[-*+]\s+)"#)
        let allHave = lines.allSatisfy { $0.hasPrefix(prefix) || $0.isEmpty }
        let out = lines.map { line -> String in
            if line.isEmpty { return line }
            if allHave { return String(line.dropFirst(prefix.count)) }
            let r = NSRange(location: 0, length: (line as NSString).length)
            let bare = strip.stringByReplacingMatches(in: line, range: r, withTemplate: "")
            return prefix + bare
        }.joined(separator: "\n") + (trailingNewline ? "\n" : "")
        replace(lr, with: out, select: NSRange(location: lr.location, length: (out as NSString).length - (trailingNewline ? 1 : 0)))
    }

    /// Continue lists / quotes when Return is pressed.
    private func continueList() -> Bool {
        let sel = textView.selectedRange()
        guard sel.length == 0 else { return false }
        let ns = textView.string as NSString
        let lr = ns.lineRange(for: NSRange(location: sel.location, length: 0))
        var line = ns.substring(with: lr)
        if line.hasSuffix("\n") { line.removeLast() }
        let re = try! NSRegularExpression(pattern: #"^(\s*(?:>\s?)*)(?:([-+*])|(\d{1,9})([.)]))(\s+)(\[[ xX]\]\s+)?(.*)$"#)
        let lns = line as NSString
        guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: lns.length)) else {
            return continueQuote(line: line, lineStart: lr.location, cursor: sel.location)
        }
        func g(_ i: Int) -> String? {
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : lns.substring(with: r)
        }
        let contentStart = lr.location + m.range(at: 7).location
        guard sel.location >= contentStart else { return false }
        let indent = g(1) ?? ""
        let content = g(7) ?? ""
        if content.trimmed.isEmpty && sel.location == lr.location + lns.length {
            // Empty item: end the list.
            replace(NSRange(location: lr.location, length: lns.length), with: indent,
                    select: NSRange(location: lr.location + (indent as NSString).length, length: 0))
            return true
        }
        var marker = g(2) ?? ""
        if let num = g(3), let n = Int(num) { marker = "\(n + 1)" + (g(4) ?? ".") }
        let task = g(6) != nil ? "[ ] " : ""
        let insert = "\n" + indent + marker + (g(5) ?? " ") + task
        textView.insertText(insert, replacementRange: sel)
        return true
    }

    private func continueQuote(line: String, lineStart: Int, cursor: Int) -> Bool {
        let re = try! NSRegularExpression(pattern: #"^(\s*(?:>\s?)+)(.*)$"#)
        let lns = line as NSString
        guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: lns.length)) else { return false }
        let prefix = lns.substring(with: m.range(at: 1))
        let content = lns.substring(with: m.range(at: 2))
        if content.trimmed.isEmpty {
            replace(NSRange(location: lineStart, length: lns.length), with: "", select: NSRange(location: lineStart, length: 0))
            return true
        }
        guard cursor >= lineStart + m.range(at: 2).location else { return false }
        textView.insertText("\n" + prefix, replacementRange: textView.selectedRange())
        return true
    }

    // MARK: - Sidebar actions

    /// Scroll editor (and preview) to a source line and put the caret there.
    func jumpTo(line: Int) {
        guard line >= 0, line < lineStarts.count else { return }
        let loc = lineStarts[line]
        textView.setSelectedRange(NSRange(location: loc, length: 0))
        if let lm = textView.layoutManager, let tc = textView.textContainer {
            let length = (textView.string as NSString).length
            lm.ensureLayout(for: tc)
            let rect = loc < length
                ? lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: loc), effectiveRange: nil)
                : lm.extraLineFragmentRect
            let clip = editorScroll.contentView
            let maxY = max(0, textView.frame.height - clip.bounds.height)
            let y = min(max(0, rect.minY + textView.textContainerOrigin.y - 6), maxY)
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
            editorScroll.reflectScrolledClipView(clip)
        }
        if mode == .preview {
            webView.evaluateJavaScript("MNote.scrollToLine(\(line), \(lineStarts.count));", completionHandler: nil)
        } else {
            splitView.window?.makeFirstResponder(textView)
        }
    }

    /// ⌘-click in the preview: select the clicked word in the source and bring it into view.
    /// `line`..<`end` is the clicked block's source range; `occurrence` says which match of
    /// `word` within the block was clicked; `clickY` is the click's height in the preview.
    func revealSource(line: Int, end: Int, word: String, occurrence: Int, clickY: Double?) {
        guard line >= 0, line < lineStarts.count else { return }
        if mode == .preview {
            // Show the source beside the preview. Wait for the switch to settle (it runs
            // its own JS first), then place the caret; the click height no longer applies.
            mode = .split
            webView.evaluateJavaScript("0") { [weak self] _, _ in
                Task { @MainActor in self?.placeRevealedCaret(line: line, end: end, word: word, occurrence: occurrence, alignY: nil) }
            }
        } else {
            placeRevealedCaret(line: line, end: end, word: word, occurrence: occurrence,
                               alignY: clickY.map { CGFloat($0 * webView.pageZoom) })
        }
    }

    private func placeRevealedCaret(line: Int, end: Int, word: String, occurrence: Int, alignY: CGFloat?) {
        let ns = textView.string as NSString
        let start = lineStarts[line]
        let stop = end > line && end < lineStarts.count ? lineStarts[end] : ns.length
        var target = NSRange(location: start, length: 0)
        if !word.isEmpty, stop > start {
            let pattern = "(?<![\\p{L}\\p{N}_])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}\\p{N}_])"
            if let re = try? NSRegularExpression(pattern: pattern) {
                let matches = re.matches(in: textView.string, range: NSRange(location: start, length: stop - start))
                if !matches.isEmpty { target = matches[min(max(0, occurrence), matches.count - 1)].range }
            }
        }
        splitView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(target)

        guard let lm = textView.layoutManager, let tc = textView.textContainer else { return }
        lm.ensureLayout(for: tc)
        let glyphs = lm.glyphRange(forCharacterRange: target, actualCharacterRange: nil)
        var rect = target.location < ns.length
            ? lm.boundingRect(forGlyphRange: glyphs, in: tc)
            : lm.extraLineFragmentRect
        rect = rect.offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
        let clip = editorScroll.contentView
        let maxY = max(0, textView.frame.height - clip.bounds.height)
        let y: CGFloat
        if let alignY {
            // Put the source line level with the click, and leave the preview where it is.
            y = rect.minY - alignY
        } else if rect.minY < clip.bounds.minY || rect.maxY > clip.bounds.maxY {
            y = rect.midY - clip.bounds.height / 2
        } else {
            y = clip.bounds.minY
        }
        followingPreview = true
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(max(0, y), maxY)))
        editorScroll.reflectScrolledClipView(clip)
        followingPreview = false
        if target.length > 0 { textView.showFindIndicator(for: target) }
    }

    /// Insert a Markdown snippet at the caret. Block snippets go on their own line(s).
    /// `select` is the range within the snippet to leave selected.
    func insertSnippet(_ snippet: String, select: NSRange? = nil, block: Bool = false) {
        if mode == .preview { mode = .split }
        var sel = textView.selectedRange()
        let ns = textView.string as NSString
        var lead = ""
        if block {
            let lr = ns.lineRange(for: NSRange(location: sel.location, length: 0))
            var lineText = ns.substring(with: lr)
            let hasNL = lineText.hasSuffix("\n")
            if hasNL { lineText.removeLast() }
            if !lineText.trimmed.isEmpty {
                sel = NSRange(location: lr.location + (lineText as NSString).length, length: 0)
                lead = "\n\n"
            }
        }
        let text = lead + snippet
        let leadLen = (lead as NSString).length
        let selection = select.map { NSRange(location: sel.location + leadLen + $0.location, length: $0.length) }
            ?? NSRange(location: sel.location + (text as NSString).length, length: 0)
        replace(sel, with: text, select: selection)
        splitView.window?.makeFirstResponder(textView)
        textView.scrollRangeToVisible(textView.selectedRange())
    }

    /// Insert the next free footnote reference at the caret and its definition at the end.
    func insertFootnote() {
        if mode == .preview { mode = .split }
        let ns = textView.string as NSString
        let re = try! NSRegularExpression(pattern: #"\[\^(\d+)\]"#)
        let used = re.matches(in: textView.string, range: NSRange(location: 0, length: ns.length))
            .compactMap { Int(ns.substring(with: $0.range(at: 1))) }
        let n = (used.max() ?? 0) + 1
        let um = textView.undoManager
        um?.beginUndoGrouping()
        let sel = textView.selectedRange()
        replace(sel, with: "[^\(n)]")
        let end = (textView.string as NSString).length
        let body = "Footnote text."
        let lead = textView.string.hasSuffix("\n\n") ? "" : (textView.string.hasSuffix("\n") ? "\n" : "\n\n")
        let def = lead + "[^\(n)]: " + body
        let bodyLoc = end + (def as NSString).length - (body as NSString).length
        replace(NSRange(location: end, length: 0), with: def, select: NSRange(location: bodyLoc, length: (body as NSString).length))
        um?.endUndoGrouping()
        um?.setActionName("Footnote")
        splitView.window?.makeFirstResponder(textView)
        textView.scrollRangeToVisible(textView.selectedRange())
    }

    // MARK: - Export & print

    private var baseName: String {
        fileURL?.deletingPathExtension().lastPathComponent ?? splitView.window?.title ?? "Untitled"
    }

    func exportHTML() {
        guard let window = splitView.window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = baseName + ".html"
        panel.directoryURL = fileURL?.deletingLastPathComponent()
        panel.beginSheetModal(for: window) { [weak self] resp in
            guard resp == .OK, let url = panel.url, let self else { return }
            let r = Markdown.render(self.text)
            let page = PreviewTemplate.standalone(body: r.html, title: r.title ?? self.baseName,
                                                  userCSS: Preferences.previewCSS(fontName: Preferences.shared.previewFontName))
            do {
                try page.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                NSAlert(error: error).beginSheetModal(for: window)
            }
        }
    }

    func exportPDF() {
        guard let window = splitView.window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = baseName + ".pdf"
        panel.directoryURL = fileURL?.deletingLastPathComponent()
        panel.beginSheetModal(for: window) { [weak self] resp in
            guard resp == .OK, let url = panel.url, let self else { return }
            self.runPrint(saveTo: url)
        }
    }

    func printDocument() { runPrint(saveTo: nil) }

    func runPrint(saveTo url: URL?, completion: (() -> Void)? = nil) {
        guard let window = splitView.window else { return }
        // The preview must be visible and up to date to print.
        let needsReveal = mode == .editor
        if needsReveal { mode = .split }
        renderTask?.cancel()
        push(Markdown.render(text).html)
        DispatchQueue.main.asyncAfter(deadline: .now() + (needsReveal ? 0.6 : 0.15)) { [weak self] in
            guard let self else { return }
            let info = (NSPrintInfo.shared.copy() as! NSPrintInfo)
            info.horizontalPagination = .fit
            info.verticalPagination = .automatic
            info.isVerticallyCentered = false
            info.topMargin = 40; info.bottomMargin = 40; info.leftMargin = 40; info.rightMargin = 40
            if let url {
                info.jobDisposition = .save
                info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
            }
            let op = self.webView.printOperation(with: info)
            op.showsPrintPanel = url == nil
            op.showsProgressPanel = true
            op.jobTitle = self.baseName
            op.view?.frame = self.webView.bounds
            let observer = PrintCompletion(completion)
            self.printObserver = observer
            op.runModal(for: window, delegate: observer,
                        didRun: #selector(PrintCompletion.printOperationDidRun(_:success:contextInfo:)),
                        contextInfo: nil)
        }
    }
}

/// Bridges NSPrintOperation's selector-based completion to a closure.
final class PrintCompletion: NSObject {
    let done: (() -> Void)?
    init(_ done: (() -> Void)?) { self.done = done }
    @objc func printOperationDidRun(_ op: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        done?()
    }
}

// MARK: - NSTextViewDelegate / NSTextStorageDelegate

extension DocumentController: NSTextViewDelegate, NSTextStorageDelegate {
    nonisolated func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                                 range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        MainActor.assumeIsolated {
            highlighter.highlight(textStorage, edited: editedRange)
        }
    }

    func textDidChange(_ notification: Notification) {
        guard !applyingExternalText else { return }
        onTextChange?(textView.string)
        textUpdated()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        updateCursorStats()
        ruler?.needsDisplay = true
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        documentUndoManager ?? view.window?.undoManager
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            return continueList()
        }
        return false
    }
}

// MARK: - WKNavigationDelegate / script messages

extension DocumentController: WKNavigationDelegate, WKScriptMessageHandler {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded = true
        webView.pageZoom = Preferences.shared.fontSize / Preferences.defaultFontSize
        if let html = pendingHTML { push(html) } else { syncScroll() }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        reloadPage()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard action.navigationType == .linkActivated, let url = action.request.url else {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        if url.scheme == Self.scheme {
            let local = URL(fileURLWithPath: url.path)
            let ext = local.pathExtension.lowercased()
            if ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtxt", "mdtext", "txt"].contains(ext) {
                NSDocumentController.shared.openDocument(withContentsOf: local, display: true) { _, _, error in
                    if let error { NSAlert(error: error).runModal() }
                }
            } else {
                NSWorkspace.shared.open(local)
            }
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if let line = body["reveal"] as? NSNumber {
            revealSource(line: line.intValue, end: (body["end"] as? NSNumber)?.intValue ?? -1,
                         word: body["word"] as? String ?? "",
                         occurrence: (body["occurrence"] as? NSNumber)?.intValue ?? 0,
                         clickY: (body["y"] as? NSNumber)?.doubleValue)
            return
        }
        if let pos = body["scrollLine"] as? NSNumber {
            previewScrolled(toLine: pos.doubleValue)
            return
        }
        if let line = body["toggleTask"] as? Int {
            toggleTask(line: line)
        } else if let line = body["toggleTask"] as? Double {
            toggleTask(line: Int(line))
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespaces) }
}
