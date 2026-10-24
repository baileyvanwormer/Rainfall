#!/bin/zsh
# Renders design/AppIcon.svg into the app icon (RF-1001).
# Quick Look renders the SVG; RenderAppIcon.swift flattens it to an opaque 1024×1024 PNG.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
qlmanage -t -s 1024 -o "$work" design/AppIcon.svg >/dev/null
swift scripts/RenderAppIcon.swift "$work/AppIcon.svg.png" App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
rm -rf "$work"
