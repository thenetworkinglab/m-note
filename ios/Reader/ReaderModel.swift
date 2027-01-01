// M-Note — Markdown editor and viewer for iPhone and iPad.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import MNoteCore
import SwiftUI
import WebKit

/// One open document: reads, renders and saves the file, and owns the page and the editor.
@MainActor
final class ReaderModel: NSObject, ObservableObject {
    enum Phase: Equatable { case loading, ready, failed(String) }
    /// Why the latest edits are not in the file yet.
    enum SaveProblem: Equatable { case changedElsewhere, missing, failed(String) }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var outline: [MarkdownHeading] = []
    @Published private(set) var fileURL: URL?
    @Published private(set) var editing = false
    @Published private(set) var canEdit = false
    @Published var saveProblem: SaveProblem?
    /// Source line at the top of the screen.
    private(set) var line = 0.0

    let webView: ReaderWebView
    let editor = MarkdownEditor()
    /// Editor and page are side by side.
    var split = false

    private weak var library: Library?
    private var documentID: UUID?
    private var access: ScopedAccess?
    private var fragment: String?
    private var html = ""
    private var loadingHTML = ""
    private var total = 1
    private var source = SourceText(Data(), decode: Markdown.text)
    /// What the file held when we last read or wrote it; anything else there is not ours to replace.
    private var savedData = Data()
    private var modified: Date?
    private var unsaved = false
    private var editorHasText = false
    private var onScreen = false
    /// A safety copy made in the background, while the user still has to settle a save problem.
    private var rescueURL: URL?
    private var fontSize = ReaderPage.defaultFontSize
    private var margins = ReaderPage.Margins()
    private var pageLoaded = false
    private var saveTask: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private var autosave: Task<Void, Never>?
    private var writing: Task<Void, Never>?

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
            self?.editor.setMargins($0)
        }
        editor.onChange = { [weak self] in self?.edited($0) }
        editor.onScroll = { [weak self] line in
            guard let self, editing else { return }
            self.line = line
            if split { run("MNoteReader.go(line, lines)", ["line": line, "lines": total]) }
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
        editor.setFontSize(fontSize)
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
            if library.editOnOpen == id { setEditing(true) }
            library.editOnOpen = nil
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Picks up changes made elsewhere, such as an edit on the Mac syncing through iCloud.
    func refresh(force: Bool = false) async {
        await save()
        guard let fileURL, phase == .ready, !unsaved else { return }
        guard force || FileReader.modified(fileURL) != modified else { return }
        do {
            try await read(fileURL)
            showPage()
        } catch {
            library?.errorMessage = error.localizedDescription
        }
    }

    private func read(_ url: URL) async throws {
        let (data, source, rendering, modified) = try await Task.detached {
            // Date first: if the file changes while we read it, the next refresh notices.
            let modified = FileReader.modified(url)
            let data = try FileReader.data(at: url)
            let source = SourceText(data, decode: Markdown.text)
            return (data, source, Markdown.render(source.text, mdx: Markdown.isMDX(url)), modified)
        }.value
        guard !unsaved else { return }   // typed while it was loading; saving will sort it out
        let sameText = editorHasText && source.text == self.source.text
        savedData = data
        self.source = source
        self.modified = modified
        canEdit = source.canEdit
        use(rendering)
        if !sameText {
            editorHasText = false
            if editing { fillEditor() }
        }
    }

    private func use(_ rendering: MarkdownRendering) {
        html = rendering.html
        if outline != rendering.headings { outline = rendering.headings }
        total = MarkdownEditing.lineStarts(source.text).count
    }

    private func showPage() { run("MNoteReader.update(html, lines)", ["html": html, "lines": total]) }

    private func loadPage() {
        guard let fileURL else { return }
        pageLoaded = false
        loadingHTML = html
        webView.loadHTMLString(ReaderPage.html(body: html, fontSize: fontSize, margins: margins), baseURL: ReaderPage.baseURL(for: fileURL))
    }

    // MARK: Actions

    func jump(to heading: MarkdownHeading) {
        line = Double(heading.line)
        if editing { editor.jump(toLine: heading.line) }
        run("MNoteReader.go(line, lines)", ["line": line, "lines": total])
        savePosition()
    }

    func setFontSize(_ size: Double) {
        fontSize = size
        applyCSS()
        editor.setFontSize(size)
    }

    private func applyCSS() {
        run("MNoteReader.setCSS(css)", ["css": ReaderPage.css(fontSize: fontSize, margins: margins)])
    }

    func find() {
        let finder = editing ? editor.textView.findInteraction : webView.findInteraction
        finder?.presentFindNavigator(showingReplace: false)
    }

    /// Shares the text as it is now, even if the last few words are not in the file yet.
    func share(_ format: ShareFormat) {
        guard let fileURL else { return }
        let data = canEdit ? source.data : savedData
        library?.share(format, file: fileURL, access: access) { data }
    }

    func savePosition() {
        saveTask?.cancel()
        if let documentID, phase == .ready { library?.setLine(line, for: documentID) }
    }

    // MARK: Editing

    func setEditing(_ on: Bool) {
        guard on != editing, canEdit || !on else { return }
        if on {
            if !editorHasText { fillEditor() }
            editing = true
            editor.scroll(toLine: line)
            // Once it is on screen.
            DispatchQueue.main.async { [editor, line] in
                editor.scroll(toLine: line)
                editor.focusIfUseful()
            }
        } else {
            editor.textView.resignFirstResponder()
            editing = false
            Task {
                await render()
                run("MNoteReader.go(line, lines)", ["line": line, "lines": total])
                await save()
            }
        }
    }

    private func fillEditor() {
        editor.setText(source.text)
        editorHasText = true
        editor.scroll(toLine: line)
    }

    private func edited(_ text: String) {
        guard text != source.text else { return }
        source.text = text
        unsaved = true
        renderTask?.cancel()
        renderTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.25))
            if !Task.isCancelled { await self?.render() }
        }
        autosave?.cancel()
        autosave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { await self?.save() }
        }
    }

    private func render() async {
        let text = source.text, mdx = Markdown.isMDX(fileURL)
        let rendering = await Task.detached(priority: .userInitiated) { Markdown.render(text, mdx: mdx) }.value
        guard text == source.text else { return }   // a newer version is on its way
        use(rendering)
        showPage()
    }

    /// A checkbox was tapped in the page.
    private func toggleTask(line: Int) {
        if canEdit, editing {
            editor.toggleTask(line: line)
        } else if canEdit {
            let starts = MarkdownEditing.lineStarts(source.text)
            if starts.indices.contains(line),
               let edit = MarkdownEditing.toggleTask(source.text, lineStart: starts[line], selection: NSRange()) {
                editorHasText = false
                edited((source.text as NSString).replacingCharacters(in: edit.range, with: edit.replacement))
            }
        } else {
            showPage()   // puts the tick back as it was
        }
    }

    // MARK: Saving

    /// Writes any edits to the file. If it can't, `saveProblem` says why and nothing is lost.
    func save(overwriting: Bool = false) async {
        autosave?.cancel()
        while let writing { await writing.value }
        guard unsaved, saveProblem == nil, fileURL != nil else { return }
        let task = Task { await write(overwriting: overwriting) }
        writing = task
        await task.value
    }

    private func write(overwriting: Bool) async {
        defer { writing = nil }
        guard let fileURL else { return }
        let source = source, known = overwriting ? nil : savedData
        let background = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(background) }
        do {
            let (data, outcome) = try await Task.detached {
                let data = source.data
                return (data, try FileWriter.save(data, to: fileURL, replacing: known))
            }.value
            switch outcome {
            case .saved(let date):
                savedData = data
                modified = date
                if self.source.text == source.text { unsaved = false }
                dropRescue()
                return
            case .changedElsewhere: saveProblem = .changedElsewhere
            case .missing: saveProblem = .missing
            }
        } catch {
            saveProblem = .failed(error.localizedDescription)
        }
        if !onScreen { rescue(tellUser: true) }
    }

    func keepMine() {
        saveProblem = nil
        Task { await save(overwriting: true) }
    }

    /// Takes the version from disk. In the editor, Undo brings this one back.
    func useTheirs() {
        saveProblem = nil
        guard let fileURL else { return }
        Task {
            do {
                let data = try await Task.detached { try FileReader.data(at: fileURL) }.value
                let theirs = SourceText(data, decode: Markdown.text)
                savedData = data
                modified = FileReader.modified(fileURL)
                canEdit = theirs.canEdit
                if editing {
                    editor.replaceAll(with: theirs.text)
                    editor.scroll(toLine: line)
                } else {
                    editorHasText = false
                }
                source = theirs
                unsaved = false
                dropRescue()
                await render()
            } catch {
                saveProblem = .failed(error.localizedDescription)
            }
        }
    }

    private func dropRescue() {
        if let rescueURL { try? FileManager.default.removeItem(at: rescueURL) }
        rescueURL = nil
    }

    func appeared() {
        onScreen = true
        if phase == .ready { Task { await refresh() } }
    }

    /// The user went to another screen: the last chance to put edits somewhere safe.
    func disappeared() {
        onScreen = false
        savePosition()
        if saveProblem != nil { rescue(tellUser: true) } else { Task { await save() } }
    }

    /// iOS may end the app without warning after this.
    func enteredBackground() {
        savePosition()
        if saveProblem != nil {
            rescue(tellUser: false)
        } else {
            Task {
                await save()
                if saveProblem != nil { rescue(tellUser: false) }
            }
        }
    }

    /// Edits that can't go into their file are kept as a separate one in M-Note's own folder.
    private func rescue(tellUser: Bool) {
        guard unsaved, let fileURL else { return }
        do {
            let url = rescueURL ?? Library.freeURL(for: fileURL.deletingPathExtension().lastPathComponent + " (unsaved copy)",
                                                   extension: fileURL.pathExtension)
            try source.data.write(to: url, options: .atomic)
            rescueURL = tellUser ? nil : url
            if tellUser { library?.errorMessage = "Your edits to “\(fileURL.lastPathComponent)” couldn't be saved there, so they are in “\(url.lastPathComponent)” in the M-Note Folder." }
        } catch {
            library?.errorMessage = "Your edits to “\(fileURL.lastPathComponent)” couldn't be saved: \(error.localizedDescription)"
        }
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
        if html != loadingHTML { showPage() }   // edited while the page was loading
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
        guard let body = message.body as? [String: Any] else { return }
        if let task = body["toggleTask"] as? NSNumber { toggleTask(line: task.intValue) }
        guard let position = body["scrollLine"] as? NSNumber, !editing || split else { return }
        line = position.doubleValue
        if editing { editor.scroll(toLine: line) }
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
