// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import AppKit

/// Gutter that numbers source lines (not wrapped fragments) for a TextKit 1 NSTextView.
final class LineNumberRuler: NSRulerView {
    /// UTF-16 offsets where each source line starts (owned by DocumentController).
    var lineStarts: [Int] = [0] { didSet { updateThickness() } }
    var font: NSFont = .monospacedDigitSystemFont(ofSize: 11, weight: .regular) { didSet { updateThickness() } }

    private var textView: NSTextView? { clientView as? NSTextView }

    init(scrollView: NSScrollView, textView: NSTextView) {
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        clipsToBounds = true
        updateThickness()
    }

    required init(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    private func updateThickness() {
        let digits = max(3, String(lineStarts.count).count)
        let w = ceil(("8" as NSString).size(withAttributes: [.font: font]).width * CGFloat(digits)) + 18
        if abs(ruleThickness - w) > 0.5 { ruleThickness = w }
        needsDisplay = true
    }

    private func lineIndex(forUTF16 offset: Int) -> Int {
        var lo = 0, hi = lineStarts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lineStarts[mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.maxX - 1, y: rect.minY, width: 1, height: rect.height).fill()

        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        let ns = tv.string as NSString
        let visible = scrollView?.contentView.bounds ?? tv.visibleRect
        let origin = tv.textContainerOrigin
        // y in ruler coordinates for a y in text view coordinates
        let offsetY = convert(NSPoint.zero, from: tv).y

        let caretLine = lineIndex(forUTF16: tv.selectedRange().location)
        let normal: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.tertiaryLabelColor]
        let current: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]

        func draw(_ n: Int, fragment: NSRect) {
            let label = "\(n + 1)" as NSString
            let attrs = n == caretLine ? current : normal
            let size = label.size(withAttributes: attrs)
            // Align the number's baseline-ish with the first line of the fragment.
            let lineH = lm.defaultLineHeight(for: tv.font ?? font)
            let y = fragment.minY + origin.y + offsetY + (lineH - size.height) / 2
            label.draw(at: NSPoint(x: bounds.maxX - 8 - size.width, y: y), withAttributes: attrs)
        }

        let glyphRange = lm.glyphRange(forBoundingRect: visible.offsetBy(dx: -origin.x, dy: -origin.y), in: tc)
        var g = glyphRange.location
        while g < NSMaxRange(glyphRange) {
            var fragGlyphs = NSRange()
            let frag = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: &fragGlyphs)
            let ch = lm.characterIndexForGlyph(at: fragGlyphs.location)
            if ch == 0 || (ch <= ns.length && ns.character(at: ch - 1) == 10) {
                draw(lineIndex(forUTF16: ch), fragment: frag)
            }
            g = NSMaxRange(fragGlyphs)
        }
        // Empty last line (after a trailing newline, or an empty document).
        let extra = lm.extraLineFragmentRect
        if extra.height > 0, extra.maxY + origin.y >= visible.minY, extra.minY + origin.y <= visible.maxY {
            draw(lineStarts.count - 1, fragment: extra)
        }
    }
}
