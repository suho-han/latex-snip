#!/bin/bash
# Builds dist/AppIcon.icns from make-icon.swift (no external image assets).
set -eo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUTPUT="$1"
if [ -z "$OUTPUT" ]; then OUTPUT="$ROOT/dist/AppIcon.icns"; fi
ICONSET="$ROOT/dist/AppIcon.iconset"

mkdir -p "$ROOT/dist"
rm -rf "$ICONSET"

/usr/bin/xcrun swift "$ROOT/scripts/make-icon.swift" "$ICONSET"
/usr/bin/iconutil -c icns "$ICONSET" -o "$OUTPUT"
echo "icon: $OUTPUT"
