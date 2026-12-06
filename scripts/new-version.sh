#!/bin/bash
# M-Note — a native macOS Markdown editor and viewer.
# Copyright (C) 2026 thenetworkinglab
# SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)
# Set VERSION for a new release: YYYY.M.D-N (no zero padding), where N counts releases
# made on the same day. Prints the new version.
#   scripts/new-version.sh        -> e.g. 2026.12.5-1, or 2026.12.5-2 if today already has -1
set -euo pipefail
cd "$(dirname "$0")/.."
today="$(date +%Y).$(date +%-m).$(date +%-d)"
current="$(tr -d '[:space:]' < VERSION 2>/dev/null || true)"
if [[ "$current" == "$today"-* ]]; then
    n=$(( ${current##*-} + 1 ))
else
    n=1
fi
echo "$today-$n" > VERSION
echo "$today-$n"
