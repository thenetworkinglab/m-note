// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import AppKit
import WebKit

/// Headless self-test used during development:
///   M-Note --snapshot <file.md> <out.png> [editor|split|preview] [--pdf out.pdf]
/// Renders a window offscreen, writes a PNG of editor + preview, then exits.
@MainActor
enum SnapshotRunner {
    static var keep: [AnyObject] = []

    static func run() {
        let args = CommandLine.arguments
        guard let k = args.firstIndex(of: "--snapshot"), args.count > k + 2 else {
            print("usage: M-Note --snapshot <file.md> <out.png> [mode] [--pdf out.pdf]")
            exit(2)
        }
        let input = URL(fileURLWithPath: args[k + 1])
        let output = URL(fileURLWithPath: args[k + 2])
        // mode may be a comma-separated sequence (e.g. "split,preview,split") applied 0.5 s apart
        let modes = args.count > k + 3 ? args[k + 3].split(separator: ",").compactMap { ViewMode(rawValue: String($0)) } : []
        let mode = modes.first ?? .split
        let pdf = args.firstIndex(of: "--pdf").flatMap { args.count > $0 + 1 ? URL(fileURLWithPath: args[$0 + 1]) : nil }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let controller = DocumentController()
        controller.fileURL = input
        controller.setText((try? String(contentsOf: input, encoding: .utf8)) ?? "# cannot read input")
        controller.mode = mode

        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 1400, height: 900),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = controller.splitView
        window.orderBack(nil)
        if ProcessInfo.processInfo.environment["MNOTE_DEBUG_FRAMES"] != nil {
            app.setActivationPolicy(.regular)
            window.makeKeyAndOrderFront(nil)
            app.activate(ignoringOtherApps: true)
            window.makeFirstResponder(controller.textView)
        }
        keep = [controller, window]

        for (i, m) in modes.dropFirst().enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 + 0.5 * Double(i)) { controller.mode = m }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0 + 0.5 * Double(max(0, modes.count - 1))) {
            if ProcessInfo.processInfo.environment["MNOTE_DEBUG_FRAMES"] != nil {
                print("split:", controller.splitView.frame, "editorScroll:", controller.editorScroll.frame,
                      "clip:", controller.editorScroll.contentView.frame,
                      "textView:", controller.textView.frame,
                      "container:", controller.textView.textContainer?.size ?? .zero,
                      "web:", controller.webView.frame)
                print("first responder:", String(describing: window.firstResponder))
                for v in controller.textView.subviews { print("  textView subview:", type(of: v), v.frame, "hidden:", v.isHidden) }
            }
            snapshot(controller: controller, to: output) {
                if let pdf {
                    controller.runPrint(saveTo: pdf) {
                        print("pdf: \(pdf.path)")
                        exit(0)
                    }
                } else {
                    exit(0)
                }
            }
        }
        app.run()
    }

    private static func snapshot(controller: DocumentController, to url: URL, done: @escaping () -> Void) {
        let split = controller.splitView
        let size = split.bounds.size
        let editorRect = controller.editorScroll.isHidden ? .zero : controller.editorScroll.frame
        var editorImage: NSImage?
        if editorRect.width > 0, let rep = controller.editorScroll.bitmapImageRepForCachingDisplay(in: controller.editorScroll.bounds) {
            controller.editorScroll.cacheDisplay(in: controller.editorScroll.bounds, to: rep)
            let img = NSImage(size: editorRect.size)
            img.addRepresentation(rep)
            editorImage = img
        }
        let webFrame = controller.webView.isHidden ? .zero : controller.webView.frame
        let finish: (NSImage?) -> Void = { webImage in
            let out = NSImage(size: size)
            out.lockFocus()
            NSColor.windowBackgroundColor.setFill()
            NSRect(origin: .zero, size: size).fill()
            editorImage?.draw(in: NSRect(x: editorRect.minX, y: size.height - editorRect.maxY,
                                         width: editorRect.width, height: editorRect.height))
            webImage?.draw(in: NSRect(x: webFrame.minX, y: size.height - webFrame.maxY,
                                      width: webFrame.width, height: webFrame.height))
            out.unlockFocus()
            if let tiff = out.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: url)
                print("snapshot: \(url.path) (\(Int(size.width))x\(Int(size.height)))")
            }
            done()
        }
        if webFrame.width > 0 {
            controller.webView.takeSnapshot(with: nil) { img, err in
                if let err { print("web snapshot error: \(err)") }
                finish(img)
            }
        } else {
            finish(nil)
        }
    }
}

/// Debug aid: with MNOTE_SELFTEST=<dir> set, a real document window runs a scripted
/// scenario (MNOTE_SELFTEST_SCENARIO = modes | features), logging state and rendering
/// the window's actual layer tree to <dir>/<step>.png. MNOTE_SELFTEST_FILE loads text.
@MainActor
enum LiveSelfTest {
    typealias Step = (String, (DocumentController) -> Void)

    static func start(_ c: DocumentController) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["MNOTE_SELFTEST"] else { return }
        // Never script a real file: macOS may restore the user's open documents, and edits
        // made by a scenario would be autosaved into them. Only untitled windows are tested.
        guard c.fileURL == nil else { return }
        if let f = env["MNOTE_SELFTEST_FILE"], let text = try? String(contentsOfFile: f, encoding: .utf8) {
            c.setText(text)
        }
        let prefs = Preferences.shared
        let saved = (prefs.lineNumbers, prefs.wordWrap, prefs.editorFontName, prefs.previewFontName, prefs.fontSize)
        let steps: [Step]
        switch env["MNOTE_SELFTEST_SCENARIO"] ?? "modes" {
        case "features":
            steps = [
                ("0-initial", { _ in }),
                ("1-numbers-selection", { c in
                    prefs.lineNumbers = true
                    c.splitView.window?.makeFirstResponder(c.textView)
                    c.textView.setSelectedRange(NSRange(location: 0, length: 60))
                }),
                ("2-nowrap", { _ in prefs.wordWrap = false }),
                ("3-jump", { c in
                    prefs.wordWrap = true
                    if c.outline.count > 4 { c.jumpTo(line: c.outline[4].line) }
                }),
                ("4-footnote", { c in c.insertFootnote() }),
                ("5-preview-jump", { c in c.mode = .preview; c.jumpTo(line: c.outline.last?.line ?? 0) }),
                ("6-help", { c in c.mode = .split; UserDefaults.standard.set("help", forKey: "sidebarTab") }),
            ]
        case "reveal":
            // JS: centre of the nth (0-based) occurrence of `text` in the rendered page.
            func locate(_ c: DocumentController, _ text: String, _ n: Int, _ done: @escaping (CGPoint) -> Void) {
                let js = """
                (function(){ var w=document.createTreeWalker(document.getElementById('content'),NodeFilter.SHOW_TEXT),k=0,node;
                  while((node=w.nextNode())){ var i=-1; while((i=node.data.indexOf(\(DocumentController.jsString(text)),i+1))>=0){
                    if(k++===\(n)){ node.parentElement.scrollIntoView({block:'center'}); var r=document.createRange(); r.setStart(node,i); r.setEnd(node,i+1); var b=r.getBoundingClientRect();
                      return [b.left+b.width/2, b.top+b.height/2]; } } } return null; })()
                """
                c.webView.evaluateJavaScript(js) { r, _ in
                    if let a = r as? [NSNumber], a.count == 2 { done(CGPoint(x: a[0].doubleValue, y: a[1].doubleValue)) }
                    else { print("   locate failed for \(text)#\(n)") }
                }
            }
            func syntheticClick(_ c: DocumentController, _ text: String, _ n: Int) {
                locate(c, text, n) { p in
                    c.webView.evaluateJavaScript("""
                    document.elementFromPoint(\(p.x),\(p.y)).dispatchEvent(new MouseEvent('click',{bubbles:true,cancelable:true,metaKey:true,clientX:\(p.x),clientY:\(p.y)}))
                    """)
                }
            }
            func realClick(_ c: DocumentController, _ text: String, _ n: Int) {
                locate(c, text, n) { p in
                    let z = c.webView.pageZoom
                    let local = NSPoint(x: p.x * z, y: c.webView.isFlipped ? p.y * z : c.webView.bounds.height - p.y * z)
                    guard let w = c.webView.window else { return }
                    let loc = c.webView.convert(local, to: nil)
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        if let e = NSEvent.mouseEvent(with: type, location: loc, modifierFlags: .command,
                                                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                                      context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) }
                    }
                }
            }
            steps = [
                ("0-split", { c in c.mode = .split }),
                ("1-third-apple-in-paragraph", { c in syntheticClick(c, "apple", 3) }),          // 0=intro, 1..4 paragraph
                ("2-banana-third-item", { c in syntheticClick(c, "banana", 2) }),
                ("3-apple-in-table", { c in syntheticClick(c, "apple", 6) }),                    // table "apple-like"
                ("4-link-text", { c in syntheticClick(c, "apple site", 0) }),
                ("5-preview-mode-real-click", { c in
                    c.mode = .preview
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { realClick(c, "fourth", 0) }
                }),
            ]
        case "sync":
            var mark = 0.0
            steps = [
                ("0-split", { c in c.mode = .split }),
                ("1-preview-user-scroll", { c in
                    c.webView.evaluateJavaScript("window.scrollTo(0, document.documentElement.scrollHeight * 0.5)")
                }),
                ("2-preview-momentum", { c in
                    // a burst of small scrolls, like a trackpad fling
                    for i in 1...12 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.025 * Double(i)) {
                            c.webView.evaluateJavaScript("window.scrollBy(0, -60)")
                        }
                    }
                }),
                ("3-editor-scroll", { c in
                    let clip = c.editorScroll.contentView
                    clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 1500))
                    c.editorScroll.reflectScrolledClipView(clip)
                    mark = clip.bounds.minY
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        print("   [3-editor-scroll] editor clip y set=\(mark) after 0.5s=\(clip.bounds.minY)")
                    }
                }),
                ("4-typing", { c in
                    mark = c.editorScroll.contentView.bounds.minY
                    let loc = c.textView.characterIndexForInsertion(at: NSPoint(x: 40, y: mark + 60))
                    c.textView.setSelectedRange(NSRange(location: loc, length: 0))
                    c.textView.insertText("typed words ", replacementRange: c.textView.selectedRange())
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        print("   [4-typing] editor clip y before=\(mark) after 0.5s=\(c.editorScroll.contentView.bounds.minY)")
                    }
                }),
                ("5-preview-bottom", { c in
                    c.webView.evaluateJavaScript("window.scrollTo(0, document.documentElement.scrollHeight)")
                }),
                ("6-preview-top", { c in c.webView.evaluateJavaScript("window.scrollTo(0, 0)") }),
            ]
        case "position":
            steps = [
                ("0-preview", { c in c.mode = .preview }),
                ("1-preview-scrolled", { c in c.webView.evaluateJavaScript("window.scrollTo(0, document.documentElement.scrollHeight * 0.6)") }),
                ("2-split", { c in c.mode = .split }),
                ("3-editor", { c in c.mode = .editor }),
                ("4-editor-scrolled", { c in c.jumpTo(line: c.outline.count > 10 ? c.outline[10].line : 0) }),
                ("5-preview", { c in c.mode = .preview }),
                ("6-editor-from-preview", { c in c.mode = .editor }),
                ("7-split-to-preview", { c in c.mode = .split }),
                ("8-preview", { c in c.mode = .preview }),
            ]
        case "fonts":
            steps = [
                ("0-initial", { _ in }),
                ("1-panel-size-up", { _ in
                    // Real NSFontManager round trip: open the panel for the editor, then send a
                    // "size up" font action, which must reach FontChooser.changeFont via target/action.
                    FontChooser.shared.show(.editor)
                    let item = NSMenuItem(); item.tag = Int(NSFontAction.sizeUpFontAction.rawValue)
                    NSFontManager.shared.modifyFont(item)
                    NSFontPanel.shared.orderOut(nil)
                }),
                ("2-editor-georgia", { _ in prefs.editorFontName = "Georgia" }),
                ("2b-preview-palatino", { _ in prefs.previewFontName = "Palatino-Roman" }),
                ("3-light-face", { _ in prefs.previewFontName = "AvenirNext-UltraLight" }),
                ("4-reset", { _ in prefs.resetFonts() }),
            ]
        default:
            steps = [("0-initial", { _ in }), ("1-editor", { $0.mode = .editor }),
                     ("2-preview", { $0.mode = .preview }), ("3-split", { $0.mode = .split })]
        }
        var t = 1.0
        for (name, action) in steps {
            t += 1.5
            DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                action(c)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { dump(c, name: name, dir: dir) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + t + 2) {
            (prefs.lineNumbers, prefs.wordWrap, prefs.editorFontName, prefs.previewFontName, prefs.fontSize) = saved
            NSApp.terminate(nil)
        }
    }

    static func dump(_ c: DocumentController, name: String, dir: String) {
        let sv = c.splitView
        let st = c.stats
        print("[\(name)] mode=\(c.mode) editor=\(c.editorScroll.frame.width) text=\(c.textView.frame.size) container=\(c.textView.textContainer?.size.width ?? 0) rulerVisible=\(c.editorScroll.rulersVisible) ruler=\(c.ruler.frame.width) hScroller=\(c.editorScroll.hasHorizontalScroller) clipBounds=\(c.editorScroll.contentView.bounds.origin) inset=\(c.editorScroll.contentView.contentInsets.left)")
        print("   stats Ln \(st.line) Col \(st.column) words=\(st.words) sel=\(st.selChars)/\(st.selWords) outline=\(c.outline.count) scrollY=\(c.editorScroll.contentView.bounds.minY) dividerLayer=\(sv.layer?.sublayers?.last?.frame ?? .zero)")
        let ts = c.textView.textStorage
        let tick = (c.text as NSString).range(of: "`", options: .backwards).location
        let codeAt = tick == NSNotFound || tick < 2 ? -1 : tick - 2
        let codeFont = codeAt >= 0 ? (ts?.attribute(.font, at: codeAt + 1, effectiveRange: nil) as? NSFont)?.fontName ?? "-" : "-"
        print("   fonts: prefs editor=\(Preferences.shared.editorFontName.isEmpty ? "default" : Preferences.shared.editorFontName) size=\(Preferences.shared.fontSize) preview=\(Preferences.shared.previewFontName.isEmpty ? "default" : Preferences.shared.previewFontName) | body=\(((ts?.length ?? 0) > 40 ? ts?.attribute(.font, at: ts!.length - 2, effectiveRange: nil) as? NSFont : nil)?.fontName ?? "-") \(c.textView.font?.pointSize ?? 0) codeSpan=\(codeFont)")
        c.webView.evaluateJavaScript("var cs = getComputedStyle(document.body); cs.fontFamily + ' / ' + cs.fontWeight") { r, _ in
            print("   [\(name)] preview body font:", r ?? "nil")
        }
        let sel = c.textView.selectedRange()
        let nsText = c.text as NSString
        let selLine = nsText.substring(to: sel.location).filter { $0 == "\n" }.count
        let lineText = nsText.substring(with: nsText.lineRange(for: NSRange(location: sel.location, length: 0))).trimmingCharacters(in: .newlines)
        let marked = (lineText as NSString).replacingCharacters(in: NSRange(location: sel.location - nsText.lineRange(for: NSRange(location: sel.location, length: 0)).location, length: sel.length), with: "[" + nsText.substring(with: sel) + "]")
        print("   [\(name)] SELECTION line \(selLine + 1): \(marked)  firstResponder=\(type(of: c.splitView.window?.firstResponder as Any))  url=\(c.webView.url?.scheme ?? "nil")")
        let total = c.topVisibleLine().1
        let caretLine = (c.text as NSString).substring(to: c.textView.selectedRange().location).filter { $0 == "\n" }.count
        c.webView.evaluateJavaScript("MNote.topLine(\(total))") { r, _ in
            let p = (r as? NSNumber)?.doubleValue ?? -1
            print(String(format: "   [%@] POSITION editorTop=%.2f previewTop=%.2f caretLine=%d", name, c.topVisibleLine().0, p, caretLine))
        }
        c.webView.evaluateJavaScript("Math.round(window.scrollY) + ' of ' + document.documentElement.scrollHeight") { r, _ in
            print("   [\(name)] preview scrollY/height:", r ?? "nil")
        }
        guard let window = sv.window, let layer = window.contentView?.superview?.layer ?? window.contentView?.layer else { return }
        let scale = window.backingScaleFactor
        let w = Int(layer.bounds.width * scale), h = Int(layer.bounds.height * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        layer.render(in: ctx)
        if let img = ctx.makeImage() {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
        }
    }
}
