#!/bin/zsh
# Renders the app icon source in design/ (AppIcon.svg or AppIcon.png) into the asset catalog (RF-1001).
# An SVG is rendered with Quick Look first; RenderAppIcon.swift flattens to an opaque 1024×1024 PNG.
set -euo pipefail
cd "$(dirname "$0")/.."
out=App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
if [[ -f design/AppIcon.svg ]]; then
  work=$(mktemp -d)
  qlmanage -t -s 1024 -o "$work" design/AppIcon.svg >/dev/null
  swift scripts/RenderAppIcon.swift "$work/AppIcon.svg.png" "$out"
  rm -rf "$work"
else
  swift scripts/RenderAppIcon.swift design/AppIcon.png "$out"
fi
