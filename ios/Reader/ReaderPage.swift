// M-Note — Markdown reader for iPhone.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation
import MNoteCore

/// The HTML page the reader shows: M-Note's normal preview page plus phone-sized styling
/// and a small script that keeps the reading position when the layout changes.
enum ReaderPage {
    static let scheme = "mnote-file"
    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtxt", "mdtext", "txt"]
    static let defaultFontSize = 17.0
    static let fontSizes = 12.0...30.0

    /// Space to the left and right of the text, in points.
    struct Margins: Equatable {
        var left = 18.0
        var right = 18.0
    }

    static func css(fontSize: Double, margins: Margins) -> String {
        """
        body { font-size: \(Int(fontSize))px; line-height: 1.55; }
        #content { max-width: none; padding: 16px \(margins.right)px 56px \(margins.left)px; }
        h1 { font-size: 1.7em; } h2 { font-size: 1.35em; } h3 { font-size: 1.15em; }
        ul, ol { padding-left: 1.5em; }
        img { height: auto; }
        a, code { overflow-wrap: anywhere; }
        pre { padding: 12px; }
        pre code { overflow-wrap: normal; }
        table { font-size: .92em; }
        th, td { padding: 6px 10px; min-width: 5.5em; }
        input[type=checkbox] { pointer-events: none; }
        """
    }

    static func html(body: String, fontSize: Double, margins: Margins) -> String {
        PreviewTemplate.livePage(body: body, scheme: scheme, userCSS: css(fontSize: fontSize, margins: margins))
    }

    /// Relative links and images resolve against the file's folder.
    static func baseURL(for file: URL) -> URL {
        var c = URLComponents()
        c.scheme = scheme
        c.host = ""
        let dir = file.deletingLastPathComponent().path
        c.path = dir.hasSuffix("/") ? dir : dir + "/"
        return c.url ?? URL(string: "\(scheme):///")!
    }

    static func lineCount(_ text: String) -> Int {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").count
    }

    /// `anchor` is the source line at the top of the screen. It follows the reader's own
    /// scrolling, and is what we return to after rotation, a text size change, or an image
    /// above the current position finishing loading.
    static let script = #"""
    (function () {
      var anchor = 0, total = 0, holdUntil = 0, lastScroll = 0, width = window.innerWidth;
      function restore() { holdUntil = Date.now() + 300; window.MNote.scrollToLine(anchor, total); }
      window.addEventListener('scroll', function () {
        if (Date.now() < holdUntil) return;
        lastScroll = Date.now();
        anchor = window.MNote.topLine(total);
      }, { passive: true });
      window.addEventListener('resize', function () {
        if (window.innerWidth === width) return;
        width = window.innerWidth;
        // iOS moves the page itself while the rotation animates, so put it back afterwards too.
        restore();
        setTimeout(restore, 250);
        setTimeout(restore, 500);
      });
      document.addEventListener('load', function (e) {
        if (e.target.tagName !== 'IMG' || anchor <= 0 || Date.now() - lastScroll < 200) return;
        if (e.target.getBoundingClientRect().top < 0) restore();
      }, true);
      window.MNoteReader = {
        go: function (line, lines) { anchor = line; total = lines; restore(); },
        goToID: function (id, lines) {
          total = lines;
          var el = document.getElementById(id) || document.getElementsByName(id)[0];
          if (!el) { restore(); return; }
          holdUntil = Date.now() + 300;
          window.MNote.scrollToLine(0, total);
          el.scrollIntoView({ block: 'start' });
          anchor = window.MNote.topLine(total);
          window.webkit.messageHandlers.mnote.postMessage({ scrollLine: anchor });
        },
        update: function (html, lines) {
          total = lines;
          window.MNote.update(html, lines);
          restore();
        },
        setCSS: function (css) {
          document.getElementById('mp-user').textContent = css;
          restore();
        }
      };
    })();
    """#
}
