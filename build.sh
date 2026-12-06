#!/bin/bash
# M-Note — a native macOS Markdown editor and viewer.
# Copyright (C) 2026 thenetworkinglab
# SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)
# Build M-Note.app with SwiftPM (works with just the Command Line Tools).
#   ./build.sh            release build -> build/M-Note.app
#   ./build.sh debug      debug build
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${1:-release}"
# Versions are YYYY.M.D-N (N = release number that day); see scripts/new-version.sh.
VERSION="$(tr -d '[:space:]' < VERSION)"
if [[ ! "$VERSION" =~ ^[0-9]{4}\.[0-9]{1,2}\.[0-9]{1,2}-[0-9]+$ ]]; then
    echo "VERSION must look like 2026.12.5-1 (got '$VERSION')" >&2
    exit 1
fi

swift build -c "$CONFIG" --product MNote
swift build -c "$CONFIG" --product mdrender
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

if [ ! -f Resources/AppIcon.icns ]; then
    echo "Generating app icon…"
    tmp="$(mktemp -d)"
    swift scripts/make_icon.swift "$tmp/icon_1024.png" >/dev/null
    set="$tmp/AppIcon.iconset"; mkdir -p "$set"
    for s in 16 32 128 256 512; do
        sips -z $s $s "$tmp/icon_1024.png" --out "$set/icon_${s}x${s}.png" >/dev/null
        d=$((s * 2))
        sips -z $d $d "$tmp/icon_1024.png" --out "$set/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "$set" -o Resources/AppIcon.icns
    rm -rf "$tmp"
fi

APP=build/M-Note.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/MNote" "$APP/Contents/MacOS/M-Note"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE "$APP/Contents/Resources/LICENSE"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$VERSION/" Resources/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
cp "$BIN/mdrender" build/mdrender

codesign --force --sign - --timestamp=none "$APP" >/dev/null
echo "Built $APP ($VERSION) and build/mdrender"
