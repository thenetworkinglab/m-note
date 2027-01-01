// M-Note — Markdown editor and viewer for iPhone and iPad.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import GameController
import MNoteCore
import SwiftUI

/// The formatting commands, as offered by the bar above the keyboard and by shortcuts.
enum FormatCommand: String, CaseIterable {
    case bold, italic, underline, strikethrough, code, link, heading1, heading2, heading3, bulletList, taskList, quote

    var title: String {
        switch self {
        case .bold: "Bold"
        case .italic: "Italic"
        case .underline: "Underline"
        case .strikethrough: "Strikethrough"
        case .code: "Code"
        case .link: "Link"
        case .heading1: "Heading 1"
        case .heading2: "Heading 2"
        case .heading3: "Heading 3"
        case .bulletList: "Bulleted List"
        case .taskList: "Task List"
        case .quote: "Quote"
        }
    }

    var symbol: String {
        switch self {
        case .bold: "bold"
        case .italic: "italic"
        case .underline: "underline"
        case .strikethrough: "strikethrough"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .link: "link"
        case .heading1: "1.square"
        case .heading2: "2.square"
        case .heading3: "3.square"
        case .bulletList: "list.bullet"
        case .taskList: "checklist"
        case .quote: "text.quote"
        }
    }

    /// Same shortcuts as the Mac app.
    var shortcut: (key: String, modifiers: UIKeyModifierFlags) {
        switch self {
        case .bold: ("b", .command)
        case .italic: ("i", .command)
        case .underline: ("u", .command)
        case .strikethrough: ("x", [.command, .shift])
        case .code: ("k", [.command, .shift])
        case .link: ("k", .command)
        case .heading1: ("1", [.command, .alternate])
        case .heading2: ("2", [.command, .alternate])
        case .heading3: ("3", [.command, .alternate])
        case .taskList: ("t", [.command, .alternate])
        case .bulletList: ("l", [.command, .alternate])
        case .quote: ("'", .command)
        }
    }

    func edit(_ text: String, _ selection: NSRange) -> TextEdit {
        func wrap(_ mark: String, _ placeholder: String) -> TextEdit {
            MarkdownEditing.wrap(text, selection: selection, prefix: mark, suffix: mark, placeholder: placeholder)
        }
        func line(_ prefix: String) -> TextEdit {
            MarkdownEditing.setLinePrefix(text, selection: selection, prefix: prefix)
        }
        switch self {
        case .bold: return wrap("**", "bold")
        case .italic: return wrap("*", "italic")
        case .underline:
            return MarkdownEditing.wrap(text, selection: selection, prefix: "<u>", suffix: "</u>", placeholder: "text")
        case .strikethrough: return wrap("~~", "text")
        case .code: return wrap("`", "code")
        case .link: return MarkdownEditing.link(text, selection: selection)
        case .heading1: return line("# ")
        case .heading2: return line("## ")
        case .heading3: return line("### ")
        case .bulletList: return line("- ")
        case .taskList: return line("- [ ] ")
        case .quote: return line("> ")
        }
    }
}

final class MarkdownTextView: UITextView {
    var onFormat: ((FormatCommand) -> Void)?
    /// Called after layout, with whether the width and height changed.
    var onResize: ((_ width: Bool, _ height: Bool) -> Void)?
    private var laidOutSize = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.size != laidOutSize else { return }
        let old = laidOutSize
        laidOutSize = bounds.size
        onResize?(old.width != bounds.width, old.height != bounds.height)
    }

    override var keyCommands: [UIKeyCommand]? {
        FormatCommand.allCases.map {
            UIKeyCommand(title: $0.title, action: #selector(format(_:)), input: $0.shortcut.key,
                         modifierFlags: $0.shortcut.modifiers, propertyList: $0.rawValue)
        }
    }

    @objc private func format(_ sender: UIKeyCommand) {
        if let name = sender.propertyList as? String, let command = FormatCommand(rawValue: name) { onFormat?(command) }
    }
}

/// The source editor: a text view with Markdown colouring, list continuation and formatting.
@MainActor
final class MarkdownEditor: NSObject {
    let textView = MarkdownTextView(usingTextLayoutManager: false)   // TextKit 1, for exact line positions
    var onChange: ((String) -> Void)?
    /// The user scrolled; gives the source line now at the top.
    var onScroll: ((Double) -> Void)?

    private let syntax = EditorSyntax()
    private var lineStarts = [0]
    private var anchor = 0.0
    private var movingItself = false
    private var highlightSkipped = false
    /// Carries on or ends a list, once the keyboard has inserted the new line.
    private var finishNewline: (() -> Void)?
    private var margins = ReaderPage.Margins()
    private var font = UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
    private var bold = UIFont.monospacedSystemFont(ofSize: 15, weight: .bold)
    private var italic = UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)

    override init() {
        super.init()
        let tv = textView
        tv.backgroundColor = .pageBackground
        tv.alwaysBounceVertical = true
        tv.contentInsetAdjustmentBehavior = .never
        tv.textContainer.lineFragmentPadding = 0
        tv.layoutManager.allowsNonContiguousLayout = false
        // "Smart" punctuation would break Markdown's own quotes and dashes.
        tv.smartQuotesType = .no
        tv.smartDashesType = .no
        tv.smartInsertDeleteType = .no
        tv.isFindInteractionEnabled = true
        tv.accessibilityLabel = "Markdown source"
        tv.inputAccessoryView = makeBar()
        tv.delegate = self
        tv.textStorage.delegate = self
        tv.onFormat = { [weak self] in self?.format($0) }
        tv.onResize = { [weak self] in self?.resized(width: $0, height: $1) }
    }

    // MARK: Text

    /// Replaces everything, as when a file is opened or has changed elsewhere.
    func setText(_ text: String) {
        textView.undoManager?.removeAllActions()
        textView.text = text
        textView.typingAttributes = baseAttributes
        textView.selectedRange = NSRange(location: 0, length: 0)
        lineStarts = MarkdownEditing.lineStarts(text)
    }

    /// Replaces everything as an ordinary edit, so Undo brings the old text back.
    func replaceAll(with text: String) {
        apply(TextEdit(range: NSRange(location: 0, length: textView.textStorage.length), replacement: text,
                       selection: NSRange(location: 0, length: 0)))
    }

    /// Makes the change the way typing would, so the keyboard and its autocorrect keep up with it.
    func apply(_ edit: TextEdit) {
        let tv = textView
        tv.unmarkText()
        select(edit.range)
        if !edit.replacement.isEmpty {
            tv.insertText(edit.replacement)
        } else if edit.range.length > 0 {
            tv.deleteBackward()
        }
        select(edit.selection)
        changed()
    }

    private func select(_ range: NSRange) {
        textView.inputDelegate?.selectionWillChange(textView)
        textView.selectedRange = range
        textView.inputDelegate?.selectionDidChange(textView)
    }

    func format(_ command: FormatCommand) {
        apply(command.edit(textView.text, textView.selectedRange))
        textView.scrollRangeToVisible(textView.selectedRange)
    }

    func toggleTask(line: Int) {
        guard line >= 0, line < lineStarts.count,
              let edit = MarkdownEditing.toggleTask(textView.text, lineStart: lineStarts[line], selection: textView.selectedRange)
        else { return }
        apply(edit)
    }

    private func changed() {
        if highlightSkipped, textView.markedTextRange == nil { highlight(nil) }
        textView.typingAttributes = baseAttributes
        let text = textView.text ?? ""
        lineStarts = MarkdownEditing.lineStarts(text)
        onChange?(text)
    }

    // MARK: Looks

    func setFontSize(_ size: Double) {
        let size = (size * 0.9).rounded()   // monospaced text looks larger than the page's
        font = .monospacedSystemFont(ofSize: size, weight: .regular)
        bold = .monospacedSystemFont(ofSize: size, weight: .bold)
        italic = font.fontDescriptor.withSymbolicTraits(.traitItalic).map { UIFont(descriptor: $0, size: size) } ?? font
        textView.typingAttributes = baseAttributes
        highlight(nil)
        scroll(toLine: anchor)
    }

    func setMargins(_ margins: ReaderPage.Margins) {
        self.margins = margins
        updateInsets()
    }

    private func updateInsets() {
        // On a wide iPad window keep lines to the same width as the page.
        let spare = textView.traitCollection.userInterfaceIdiom == .pad ? max(0, (textView.bounds.width - 880) / 2) : 0
        let insets = UIEdgeInsets(top: 16, left: margins.left + spare, bottom: 56, right: margins.right + spare)
        if textView.textContainerInset != insets { textView.textContainerInset = insets }
    }

    private var baseAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        return [.font: font, .foregroundColor: UIColor.label, .paragraphStyle: paragraph]
    }

    private func highlight(_ edited: NSRange?) {
        highlightSkipped = false
        let storage = textView.textStorage
        guard let (range, styles) = syntax.scan(storage.string, edited: edited) else { return }
        let base = baseAttributes
        let wanted = NSMutableAttributedString(string: (storage.string as NSString).substring(with: range), attributes: base)
        for (r, style) in styles {
            let r = NSRange(location: r.location - range.location, length: r.length)
            guard r.location >= 0, NSMaxRange(r) <= wanted.length else { continue }   // a fence line beyond the edit
            if style == .codeBlock { wanted.setAttributes(base, range: r) }
            wanted.addAttributes(attributes(style), range: r)
        }
        // Touch only what really changes, and only our own attributes: the keyboard keeps some of
        // its own in the text, such as the underline on a corrected word.
        for key in [NSAttributedString.Key.font, .foregroundColor, .strikethroughStyle, .paragraphStyle] {
            wanted.enumerateAttribute(key, in: NSRange(location: 0, length: wanted.length)) { value, r, _ in
                let value = value as? NSObject
                let target = NSRange(location: r.location + range.location, length: r.length)
                var wrong: [NSRange] = []
                storage.enumerateAttribute(key, in: target) { old, piece, _ in
                    if old as? NSObject != value { wrong.append(piece) }
                }
                for piece in wrong {
                    if let value { storage.addAttribute(key, value: value, range: piece) } else { storage.removeAttribute(key, range: piece) }
                }
            }
        }
    }

    private func attributes(_ style: EditorSyntax.Style) -> [NSAttributedString.Key: Any] {
        switch style {
        case .strong: [.font: bold]
        case .emphasis: [.font: italic]
        case .strikethrough: [.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: UIColor.secondaryLabel]
        case .html: [.foregroundColor: UIColor.systemGray]
        case .link, .url: [.foregroundColor: UIColor.link]
        case .footnote: [.foregroundColor: UIColor.systemPurple]
        case .code, .codeBlock: [.foregroundColor: UIColor.systemPink, .font: font]
        case .marker: [.foregroundColor: UIColor.systemOrange, .font: bold]
        case .heading: [.foregroundColor: UIColor.systemBlue, .font: bold]
        case .quote, .linkTarget, .definition, .rule, .fence: [.foregroundColor: UIColor.secondaryLabel]
        }
    }

    // MARK: Position

    /// Shows `line` at the top. Before the view is on screen this waits for its first layout.
    func scroll(toLine line: Double) {
        anchor = line
        guard textView.window != nil, textView.bounds.width > 0 else { return }
        movingItself = true
        textView.setContentOffset(CGPoint(x: 0, y: offset(ofLine: line)), animated: false)
        movingItself = false
    }

    /// Goes to a heading and puts the cursor there.
    func jump(toLine line: Int) {
        guard line >= 0, line < lineStarts.count else { return }
        textView.selectedRange = NSRange(location: lineStarts[line], length: 0)
        scroll(toLine: Double(line))
    }

    /// Starts typing straight away if there is nothing to read first, or a real keyboard.
    func focusIfUseful() {
        if textView.textStorage.length == 0 || GCKeyboard.coalesced != nil { textView.becomeFirstResponder() }
    }

    private var maxOffset: CGFloat { max(0, textView.contentSize.height - textView.bounds.height) }

    private func rect(ofCharacter i: Int) -> CGRect {
        let lm = textView.layoutManager
        return i < textView.textStorage.length
            ? lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: i), effectiveRange: nil)
            : lm.extraLineFragmentRect
    }

    /// Top and bottom of a source line, which may wrap over several rows.
    private func extent(ofLine line: Int) -> (top: CGFloat, bottom: CGFloat) {
        let start = lineStarts[line]
        let end = (line + 1 < lineStarts.count ? lineStarts[line + 1] : textView.textStorage.length) - 1
        return (rect(ofCharacter: start).minY, rect(ofCharacter: max(start, end)).maxY)
    }

    private func offset(ofLine pos: Double) -> CGFloat {
        if pos <= 0 { return 0 }
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        if pos >= Double(lineStarts.count) { return maxOffset }
        let (top, bottom) = extent(ofLine: Int(pos))
        return min(max(0, top + (bottom - top) * (pos - pos.rounded(.down)) + textView.textContainerInset.top - 8), maxOffset)
    }

    private func topLine() -> Double {
        let y = textView.contentOffset.y
        if y <= 1 || textView.textStorage.length == 0 { return 0 }
        if y >= maxOffset - 1 { return Double(lineStarts.count) }
        let lm = textView.layoutManager
        let target = y - textView.textContainerInset.top + 8
        let character = lm.characterIndexForGlyph(at: lm.glyphIndex(for: CGPoint(x: 0, y: max(0, target)), in: textView.textContainer))
        let line = max(0, (lineStarts.firstIndex { $0 > character } ?? lineStarts.count) - 1)
        let (top, bottom) = extent(ofLine: line)
        return Double(line) + (bottom > top ? max(0, min(0.999, Double((target - top) / (bottom - top)))) : 0)
    }

    private func resized(width: Bool, height: Bool) {
        let line = anchor
        updateInsets()
        if width, !textView.isFirstResponder {
            scroll(toLine: line)
        } else if textView.isFirstResponder {
            // The keyboard came up or the screen turned: keep the cursor in view.
            DispatchQueue.main.async { [textView] in textView.scrollRangeToVisible(textView.selectedRange) }
        }
    }

    // MARK: Bar above the keyboard

    private func makeBar() -> UIView {
        func button(_ title: String, _ symbol: String, menu: UIMenu? = nil, _ action: @escaping () -> Void = {}) -> UIButton {
            var config = UIButton.Configuration.plain()
            config.image = UIImage(systemName: symbol)
            config.preferredSymbolConfigurationForImage = .init(pointSize: 17)
            config.baseForegroundColor = .label
            config.contentInsets = .zero
            let b = UIButton(configuration: config, primaryAction: menu == nil ? UIAction { _ in action() } : nil)
            b.menu = menu
            b.showsMenuAsPrimaryAction = menu != nil
            b.accessibilityLabel = title
            b.widthAnchor.constraint(equalToConstant: 46).isActive = true
            return b
        }
        func format(_ c: FormatCommand) -> UIButton { button(c.title, c.symbol) { [weak self] in self?.format(c) } }

        let headings = UIMenu(children: [FormatCommand.heading1, .heading2, .heading3].map { c in
            UIAction(title: c.title, image: UIImage(systemName: c.symbol)) { [weak self] _ in self?.format(c) }
        })
        let buttons = UIStackView(arrangedSubviews: [
            button("Undo", "arrow.uturn.backward") { [weak self] in self?.textView.undoManager?.undo() },
            button("Redo", "arrow.uturn.forward") { [weak self] in self?.textView.undoManager?.redo() },
            button("Heading", "number", menu: headings),
            format(.bold), format(.italic), format(.taskList), format(.bulletList), format(.link),
            format(.code), format(.quote), format(.underline), format(.strikethrough),
        ])
        let scroller = UIScrollView()
        scroller.showsHorizontalScrollIndicator = false
        scroller.addSubview(buttons)
        let hide = button("Hide Keyboard", "keyboard.chevron.compact.down") { [weak self] in self?.textView.resignFirstResponder() }

        let bar = UIInputView(frame: CGRect(x: 0, y: 0, width: 320, height: 48), inputViewStyle: .keyboard)
        for v in [buttons, scroller, hide] { v.translatesAutoresizingMaskIntoConstraints = false }
        bar.addSubview(scroller)
        bar.addSubview(hide)
        let safe = bar.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scroller.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 6),
            scroller.trailingAnchor.constraint(equalTo: hide.leadingAnchor),
            scroller.topAnchor.constraint(equalTo: bar.topAnchor),
            scroller.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            hide.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -6),
            hide.topAnchor.constraint(equalTo: bar.topAnchor),
            hide.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            buttons.leadingAnchor.constraint(equalTo: scroller.contentLayoutGuide.leadingAnchor),
            buttons.trailingAnchor.constraint(equalTo: scroller.contentLayoutGuide.trailingAnchor),
            buttons.topAnchor.constraint(equalTo: scroller.contentLayoutGuide.topAnchor),
            buttons.bottomAnchor.constraint(equalTo: scroller.contentLayoutGuide.bottomAnchor),
            buttons.heightAnchor.constraint(equalTo: scroller.frameLayoutGuide.heightAnchor),
        ])
        return bar
    }
}

extension MarkdownEditor: UITextViewDelegate, NSTextStorageDelegate {
    nonisolated func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorage.EditActions,
                                 range: NSRange, changeInLength delta: Int) {
        guard mask.contains(.editedCharacters) else { return }
        MainActor.assumeIsolated {
            // Restyling half-composed text (Japanese, accents held down…) would break it off.
            if textView.markedTextRange != nil { highlightSkipped = true } else { highlight(range) }
        }
    }

    func textViewDidChange(_ textView: UITextView) {
        changed()
        if let finish = finishNewline {
            finishNewline = nil
            finish()   // comes back here for its own changes
        }
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard text == "\n", let edit = MarkdownEditing.newline(textView.text, selection: range) else { return true }
        // The keyboard puts in the new line itself, so it keeps up with the text; the rest follows
        // as ordinary key presses.
        finishNewline = {
            if edit.range == range {
                textView.insertText(String(edit.replacement.dropFirst()))   // the next list marker
            } else {
                // An empty item: take back the new line and the marker, leaving any indent.
                for _ in 0...(edit.range.length - (edit.replacement as NSString).length) { textView.deleteBackward() }
            }
        }
        return true
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !movingItself, textView.window != nil else { return }
        anchor = topLine()
        onScroll?(anchor)
    }
}

struct EditorView: UIViewRepresentable {
    let editor: MarkdownEditor
    func makeUIView(context: Context) -> UITextView { editor.textView }
    func updateUIView(_ view: UITextView, context: Context) {}
}
