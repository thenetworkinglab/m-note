#!/bin/bash
# Build M-Note.app with SwiftPM (works with just the Command Line Tools).
#   ./build.sh            release build -> build/M-Note.app
#   ./build.sh debug      debug build
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${1:-release}"
VERSION="$(cat VERSION 2>/dev/null || echo 0.0.0)"
BUILD_NUM="$(date +%Y%m%d%H%M)"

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
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUM/" Resources/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
cp "$BIN/mdrender" build/mdrender

codesign --force --sign - --timestamp=none "$APP" >/dev/null
echo "Built $APP ($VERSION) and build/mdrender"
