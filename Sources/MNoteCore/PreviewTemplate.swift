// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

public enum PreviewTemplate {
    public static let css = #"""
:root {
  color-scheme: light dark;
  --fg: #1f2328; --muted: #59636e; --bg: #ffffff; --border: #d1d9e0; --border-muted: #d1d9e0b3;
  --code-bg: #f6f8fa; --inline-code-bg: #818b981f; --link: #0969da; --mark: #fff8c5;
  --note: #0969da; --tip: #1a7f37; --important: #8250df; --warning: #9a6700; --caution: #d1242f;
  --hl-kw: #cf222e; --hl-str: #0a3069; --hl-com: #6e7781; --hl-num: #0550ae; --hl-fn: #8250df;
  --hl-ty: #953800; --hl-bi: #0550ae; --hl-var: #953800; --hl-meta: #6639ba; --hl-tag: #116329;
  --hl-attr: #0550ae; --hl-add-bg: #dafbe1; --hl-add: #116329; --hl-del-bg: #ffebe9; --hl-del: #82071e;
}
@media (prefers-color-scheme: dark) {
  :root {
    --fg: #e6edf3; --muted: #9198a1; --bg: #1e1f22; --border: #3d444d; --border-muted: #3d444db3;
    --code-bg: #2a2c30; --inline-code-bg: #656c7633; --link: #4493f8; --mark: #bb800926;
    --note: #4493f8; --tip: #3fb950; --important: #ab7df8; --warning: #d29922; --caution: #f85149;
    --hl-kw: #ff7b72; --hl-str: #a5d6ff; --hl-com: #8b949e; --hl-num: #79c0ff; --hl-fn: #d2a8ff;
    --hl-ty: #ffa657; --hl-bi: #79c0ff; --hl-var: #ffa657; --hl-meta: #d2a8ff; --hl-tag: #7ee787;
    --hl-attr: #79c0ff; --hl-add-bg: #2ea04326; --hl-add: #aff5b4; --hl-del-bg: #f8514926; --hl-del: #ffdcd7;
  }
}
* { box-sizing: border-box; }
html { -webkit-text-size-adjust: 100%; }
body {
  margin: 0; background: var(--bg); color: var(--fg);
  font: 16px/1.6 -apple-system, BlinkMacSystemFont, "Helvetica Neue", Helvetica, Arial, sans-serif;
  -webkit-font-smoothing: antialiased; word-wrap: break-word;
}
#content { max-width: 880px; margin: 0 auto; padding: 28px 40px 96px; }
#content > :first-child { margin-top: 0 !important; }
p, blockquote, ul, ol, dl, table, pre, details, .table-wrap, .callout { margin: 0 0 16px; }
h1, h2, h3, h4, h5, h6 { margin: 24px 0 16px; font-weight: 600; line-height: 1.25; }
h1 { font-size: 2em; padding-bottom: .3em; border-bottom: 1px solid var(--border-muted); }
h2 { font-size: 1.5em; padding-bottom: .3em; border-bottom: 1px solid var(--border-muted); }
h3 { font-size: 1.25em; } h4 { font-size: 1em; } h5 { font-size: .875em; }
h6 { font-size: .85em; color: var(--muted); }
a { color: var(--link); text-decoration: none; }
a:hover { text-decoration: underline; }
strong { font-weight: 600; }
hr { height: .25em; padding: 0; margin: 24px 0; background: var(--border); border: 0; }
img { max-width: 100%; box-sizing: content-box; }
mark { background: var(--mark); color: inherit; }
blockquote { padding: 0 1em; color: var(--muted); border-left: .25em solid var(--border); }
blockquote > :last-child { margin-bottom: 0; }
ul, ol { padding-left: 2em; }
li + li { margin-top: .25em; }
li > p { margin-top: 16px; }
li > ul, li > ol { margin: .25em 0 0; }
ul.contains-task-list { padding-left: 1.4em; }
li.task-list-item { list-style: none; }
li.task-list-item > input, li.task-list-item > p > input { margin: 0 .35em .2em -1.4em; vertical-align: middle; cursor: pointer; }
code, kbd, pre, samp { font-family: ui-monospace, "SF Mono", SFMono-Regular, Menlo, monospace; }
code { padding: .2em .4em; font-size: 85%; white-space: break-spaces; background: var(--inline-code-bg); border-radius: 6px; }
pre { padding: 16px; overflow: auto; font-size: 85%; line-height: 1.45; background: var(--code-bg); border-radius: 6px; }
pre code { padding: 0; font-size: 100%; white-space: pre; background: transparent; border-radius: 0; }
kbd { display: inline-block; padding: 3px 5px; font-size: 11px; line-height: 10px; border: 1px solid var(--border); border-bottom-width: 2px; border-radius: 6px; background: var(--code-bg); }
.table-wrap { overflow-x: auto; }
table { border-spacing: 0; border-collapse: collapse; margin: 0; }
th, td { padding: 6px 13px; border: 1px solid var(--border); }
th { font-weight: 600; }
tbody tr:nth-child(2n) { background: var(--code-bg); }
details > summary { cursor: pointer; }
.footnotes { font-size: 85%; color: var(--muted); border-top: 1px solid var(--border); margin-top: 32px; padding-top: 8px; }
.footnotes ol { padding-left: 1.5em; }
.footnote-ref a { font-size: .75em; }
.callout { padding: 8px 16px; border-left: .25em solid var(--c); }
.callout > :last-child { margin-bottom: 0; }
.callout-title { color: var(--c); font-weight: 600; margin-bottom: 8px; }
.callout-title::before { margin-right: .45em; }
.callout-note { --c: var(--note); } .callout-note .callout-title::before { content: "ⓘ"; }
.callout-tip { --c: var(--tip); } .callout-tip .callout-title::before { content: "✦"; }
.callout-important { --c: var(--important); } .callout-important .callout-title::before { content: "❢"; }
.callout-warning { --c: var(--warning); } .callout-warning .callout-title::before { content: "⚠"; }
.callout-caution { --c: var(--caution); } .callout-caution .callout-title::before { content: "⊘"; }
.hl-kw { color: var(--hl-kw); } .hl-str { color: var(--hl-str); } .hl-com { color: var(--hl-com); font-style: italic; }
.hl-num { color: var(--hl-num); } .hl-fn { color: var(--hl-fn); } .hl-ty { color: var(--hl-ty); }
.hl-bi { color: var(--hl-bi); } .hl-var { color: var(--hl-var); } .hl-meta { color: var(--hl-meta); }
.hl-tag { color: var(--hl-tag); } .hl-attr { color: var(--hl-attr); }
.hl-add { color: var(--hl-add); background: var(--hl-add-bg); display: inline-block; min-width: 100%; }
.hl-del { color: var(--hl-del); background: var(--hl-del-bg); display: inline-block; min-width: 100%; }
@media print {
  :root { --fg: #1f2328; --muted: #59636e; --bg: #fff; --border: #d1d9e0; --code-bg: #f6f8fa; --link: #0969da;
    --hl-kw: #cf222e; --hl-str: #0a3069; --hl-com: #6e7781; --hl-num: #0550ae; --hl-fn: #8250df; --hl-ty: #953800; }
  #content { max-width: none; padding: 0; }
  pre, blockquote, table, img, .callout { page-break-inside: avoid; }
  h1, h2, h3 { page-break-after: avoid; }
  pre code { white-space: pre-wrap; }
}
"""#

    static let script = #"""
(function () {
  var content = document.getElementById('content');
  function post(msg) {
    try { window.webkit.messageHandlers.mnote.postMessage(msg); } catch (e) {}
  }
  function topOf(el) { return el.getBoundingClientRect().top + window.scrollY; }
  // Scrolls we cause ourselves (following the editor, re-rendering) must not be reported
  // back to the app, or the two panes would chase each other.
  var quietUntil = 0, queued = false, total = 0;
  function quiet() { quietUntil = Date.now() + 200; }
  window.addEventListener('scroll', function () {
    if (queued || Date.now() < quietUntil) return;
    queued = true;
    requestAnimationFrame(function () {
      queued = false;
      if (Date.now() >= quietUntil) post({ scrollLine: window.MNote.topLine(total) });
    });
  }, { passive: true });
  window.MNote = {
    update: function (html, lines) { quiet(); if (lines) total = lines; content.innerHTML = html; },
    scrollToLine: function (line, lines) {
      quiet(); total = lines;
      var maxY = document.documentElement.scrollHeight - window.innerHeight;
      if (line <= 0) { window.scrollTo(0, 0); return; }
      if (line >= lines) { window.scrollTo(0, maxY); return; }
      var els = content.querySelectorAll('[data-line]');
      var prevEl = null, prevL = 0, nextY = null, nextL = lines;
      for (var i = 0; i < els.length; i++) {
        var l = +els[i].getAttribute('data-line');
        if (l <= line) { prevEl = els[i]; prevL = l; }
        else { nextY = topOf(els[i]); nextL = l; break; }
      }
      var prevY = prevEl ? topOf(prevEl) : 0;
      if (nextY === null) nextY = document.documentElement.scrollHeight;
      var frac = nextL > prevL ? (line - prevL) / (nextL - prevL) : 0;
      window.scrollTo(0, Math.max(0, prevY + (nextY - prevY) * frac - 16));
    },
    // Inverse of scrollToLine: the (fractional) source line at the top of the view.
    topLine: function (total) {
      var y = window.scrollY;
      var maxY = document.documentElement.scrollHeight - window.innerHeight;
      if (y <= 1) return 0;
      if (y >= maxY - 1) return total;
      var target = y + 16;
      var els = content.querySelectorAll('[data-line]');
      var prevY = 0, prevL = 0, nextY = document.documentElement.scrollHeight, nextL = total;
      for (var i = 0; i < els.length; i++) {
        var t = topOf(els[i]), l = +els[i].getAttribute('data-line');
        if (t <= target) { prevY = t; prevL = l; }
        else { nextY = t; nextL = l; break; }
      }
      var frac = nextY > prevY ? Math.min(1, (target - prevY) / (nextY - prevY)) : 0;
      return prevL + (nextL - prevL) * frac;
    }
  };
  // ⌘-click: tell the app which source block, word and occurrence was clicked.
  var WORD = /[\p{L}\p{N}_]/u;
  function reveal(e) {
    var els = content.querySelectorAll('[data-line]');
    var block = e.target.closest ? e.target.closest('[data-line]') : null;
    if (!block) {   // between blocks: use the last block above the click
      for (var k = 0; k < els.length; k++) {
        if (els[k].getBoundingClientRect().top <= e.clientY) block = els[k]; else break;
      }
    }
    if (!block) return;
    var idx = Array.prototype.indexOf.call(els, block);
    var next = idx >= 0 && idx + 1 < els.length ? +els[idx + 1].getAttribute('data-line') : -1;
    var word = '', occurrence = 0;
    var r = document.caretRangeFromPoint(e.clientX, e.clientY);
    if (r && r.startContainer.nodeType === 3 && block.contains(r.startContainer)) {
      var node = r.startContainer, t = node.data, a = r.startOffset, b = r.startOffset;
      while (a > 0 && WORD.test(t[a - 1])) a--;
      while (b < t.length && WORD.test(t[b])) b++;
      word = t.slice(a, b);
      if (word) {
        var pre = document.createRange();
        pre.setStart(block, 0); pre.setEnd(node, a);
        var esc = word.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
        var m = pre.toString().match(new RegExp('(?<![\\p{L}\\p{N}_])' + esc + '(?![\\p{L}\\p{N}_])', 'gu'));
        occurrence = m ? m.length : 0;
      }
    }
    post({ reveal: +block.getAttribute('data-line'), end: next, word: word,
           occurrence: occurrence, y: e.clientY });
  }
  document.addEventListener('click', function (e) {
    if (e.metaKey) { e.preventDefault(); e.stopPropagation(); reveal(e); return; }
    var box = e.target.closest('input[data-task-line]');
    if (box) { post({ toggleTask: +box.getAttribute('data-task-line') }); return; }
    var a = e.target.closest('a[href^="#"]');
    if (a) {
      e.preventDefault();
      var id = decodeURIComponent(a.getAttribute('href').slice(1));
      var el = document.getElementById(id) || document.getElementsByName(id)[0];
      if (el) el.scrollIntoView({ behavior: 'smooth', block: 'start' });
    }
  });
})();
"""#

    /// Page used inside the app's live preview. Scripts embedded in the
    /// Markdown are blocked by the CSP; only our own nonce'd script runs.
    public static func livePage(body: String, scheme: String, userCSS: String = "") -> String {
        let nonce = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let csp = "default-src 'none'; img-src \(scheme): https: http: data:; media-src \(scheme): https: http: data:; " +
            "style-src 'unsafe-inline'; font-src \(scheme): data:; script-src 'nonce-\(nonce)'"
        return """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="\(csp)">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>\(css)</style><style id="mp-user">\(userCSS)</style></head>
        <body><article id="content">\(body)</article>
        <script nonce="\(nonce)">\(script)</script>
        </body></html>
        """
    }

    /// Self-contained HTML for export.
    public static func standalone(body: String, title: String, userCSS: String = "") -> String {
        """
        <!DOCTYPE html>
        <html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="generator" content="M-Note">
        <title>\(HTML.escape(title))</title>
        <style>\(css)</style>\(userCSS.isEmpty ? "" : "<style>\(userCSS)</style>")</head>
        <body><article id="content">
        \(body)</article></body></html>

        """
    }
}
