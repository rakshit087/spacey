#!/usr/bin/env bash
# Renders Spacey's icon (the orb, default accent) from AppIcon.swift into
# Resources/Icon/icon.icns (bundled) and site/icon.png. Run after changing the icon drawing.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -q --product Spacey
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
SPACEY_WRITE_ICONSET="$work/Spacey.iconset" SPACEY_MOCK=1 .build/debug/Spacey
iconutil -c icns "$work/Spacey.iconset" -o Resources/Icon/icon.icns
cp "$work/Spacey.iconset/icon_256x256@2x.png" site/icon.png
echo "Wrote Resources/Icon/icon.icns and site/icon.png"
