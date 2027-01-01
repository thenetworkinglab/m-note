# M-Note

A small, native Markdown editor and viewer for the Mac — in the spirit of MacDown, built
for current macOS with SwiftUI + AppKit — with a companion app for
[iPhone and iPad](#iphone-and-ipad). No third-party dependencies: the Markdown parser,
syntax highlighter and preview styling are all part of this repo.

Made by thenetworkinglab.

## Mac features

- Side-by-side editor and live preview (or editor-only / preview-only: ⌘1 ⌘2 ⌘3)
- Editor and preview scroll together, whichever one you scroll; switching views keeps your place
- ⌘-click a word in the preview to select it in the source (switches to split view if needed)
- New windows open at the size you last resized a window to
- CommonMark plus GitHub extras: tables, task lists, ~~strikethrough~~, footnotes,
  autolinks, `> [!NOTE]`-style callouts, raw HTML (`<details>`, `<kbd>`, …)
- Click a task checkbox in the preview to tick it in the source
- Code-block highlighting for C/C++, Swift, Python, JS/TS, Go, Rust, shell, SQL,
  diff, HTML/XML, asm, BASIC, Pascal and more
- Help ▸ Markdown Guide (⌘?) shows the syntax next to what it produces
- Opens [`.mdx` files](#mdx-files) too
- Relative images load from next to the file; links to other `.md` files open in M-Note
- Markdown colouring in the editor, list/quote continuation on Return
- Format menu: Bold ⌘B, Italic ⌘I, Underline ⌘U, Strikethrough ⇧⌘X, Link ⌘K, Code ⇧⌘K,
  headings ⌥⌘1–3, lists, task lists ⌥⌘T, quotes
- Collapsible sidebar (⌃⌘S) with a clickable heading outline and a Markdown cheat sheet
  that inserts each element at the cursor
- Optional line numbers (⌃⌘L) and word wrap toggle (⌃⌘W)
- Export to HTML (⇧⌘E) or paginated PDF; Print
- Light and dark mode; text size ⌘+ / ⌘− / ⌘0 (applies to editor and preview)
- Choose fonts with the standard macOS Fonts panel: View ▸ Editor Font… (⌘T) and
  Preview Font… (⇧⌘T), or in Settings. Code stays monospaced; exports use the preview font
- Word / character / line counts and reading time in the status bar, plus a live count
  of the selected text

Scripts embedded in Markdown files are blocked in the preview (Content-Security-Policy),
and the preview only reads image/media files from disk.

## iPhone and iPad

The companion app uses the same Markdown engine. It needs iOS or iPadOS 17 or later.

- Opens and edits Markdown files from the Files app, including iCloud Drive
- Open a whole folder and relative images and links between its files work too (iOS only
  lets an app read what you picked, so a file opened on its own can't load its images)
- New files, in the app's own folder or any folder you opened
- On an iPad, editor and preview side by side, scrolling together
- Markdown colouring, list/quote continuation on Return, a formatting bar above the
  on-screen keyboard, and the Mac app's formatting shortcuts on a real one
- Tap a task checkbox to tick it in the file
- Share a document as its Markdown file or as a PDF, from the document itself or by touching
  and holding a file in a list
- Markdown Guide: the **?** button on the first screen, or the ⋯ menu in a document
- Outline, find, adjustable text size, dark mode
- Remembers your place in each file, and picks up changes made elsewhere

Edits are saved as you type. If the file was changed somewhere else in the meantime, M-Note
asks which version to keep instead of overwriting it. Edits that can't be saved to their file
are kept as an “unsaved copy” in the M-Note folder in Files. Line endings are left as they
were, and files that aren't UTF-8 open read-only.

## MDX files

`.mdx` files are shown as Markdown; their code is never run. Imports, exports and comments
are left out of the preview, text inside components is shown as usual, and a component with
no text inside appears as its name, such as `<Chart />`.

## Building

### Mac app

Needs macOS 14+ and the Swift toolchain (Xcode or just the Command Line Tools).

```sh
./build.sh
```

This produces `build/M-Note.app` (ad-hoc signed) and `build/mdrender`. Copy the app to
`/Applications` and pick it under *Get Info → Open with → Change All…* for `.md` files
if you want it as the default.

Versions use calendar versioning: `YYYY.M.D-N`, where `N` counts releases made that day
(e.g. `2026.12.5-1` is the first release on 5 December 2026). The current version is in
`VERSION`; run `scripts/new-version.sh` to set it for a new release.

`mdrender` is a command-line front end to the same engine:

```sh
build/mdrender README.md > readme.html
build/mdrender --standalone README.md > readme.html   # with styles
```

### iPhone and iPad app

`ios/M-Note.xcodeproj` needs full Xcode with the iOS platform installed. To put the app on
your device, create `ios/Signing.xcconfig` (ignored by git) containing
`DEVELOPMENT_TEAM = <your team ID>`, open the project, choose your device and press Run.

## Layout

| Path | What |
|------|------|
| `Sources/MNoteCore` | Shared by both apps: Markdown → HTML engine, MDX, highlighters, editing commands, preview CSS/JS, Markdown guide |
| `Sources/MNote` | The Mac app: document model, editor/preview controller, menus |
| `Sources/mdrender` | CLI renderer |
| `ios/` | The iPhone and iPad app and its Xcode project |
| `scripts/make_icon.swift` | Draws the app icon (run by `build.sh` when the icon is missing) |
| `docs/sample.md` | Feature tour / syntax cheat sheet |

For development, `M-Note --snapshot file.md out.png [editor|split|preview] [--pdf out.pdf]`
renders a window offscreen to a PNG (and optionally exports a PDF), then exits.
Setting `MNOTE_SELFTEST=<dir>` (with optional `MNOTE_SELFTEST_SCENARIO=modes|features|fonts`
and `MNOTE_SELFTEST_FILE=<file.md>`) drives a real window through a scripted scenario and
saves renders of its layer tree to `<dir>`. It only scripts untitled windows; launch with
`-ApplePersistenceIgnoreState YES` so macOS doesn't reopen your real documents.
`MNOTE_LOG_WINDOWS=<file>` logs launch events and the visible windows (to check, for
example, that opening a file from Finder doesn't also open a blank window).

## Privacy

M-Note collects no data. See the [privacy policy](PRIVACY.md).

## License

Copyright © 2026 thenetworkinglab.

M-Note is free software: you can redistribute it and/or modify it under the terms of the
GNU General Public License as published by the Free Software Foundation, either version 3
of the License, or (at your option) any later version.

It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without
even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See
[LICENSE](LICENSE) for the full text.
