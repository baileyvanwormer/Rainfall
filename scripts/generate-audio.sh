#!/bin/zsh
# Regenerates the synthesized rain loop and bell (RF-202, RF-207). Music is imported separately:
#   python3 -I scripts/import_music.py <folder with Lofi1.mp3, Jazz1.mp3, ...>
set -euo pipefail
cd "$(dirname "$0")/.."
build_dir=$(mktemp -d)
swiftc -O scripts/GenerateRainAndBell.swift -o "$build_dir/generate"
"$build_dir/generate" App/Resources/Audio
rm -rf "$build_dir"
# Notification sounds must be PCM in a .caf (RF-503).
afconvert -f caff -d LEI16 App/Resources/Audio/bell.m4a App/Resources/Audio/bell.caf
