#!/bin/zsh
# Regenerates the placeholder audio and manifest (RF-201, RF-202, RF-206, RF-207).
# Bundled starter set -> App/Resources/Audio, remote-only tracks -> content/ (upload to S3).
set -euo pipefail
cd "$(dirname "$0")/.."
build_dir=$(mktemp -d)
swiftc -O scripts/GeneratePlaceholderAudio.swift -o "$build_dir/generate"
"$build_dir/generate" App/Resources/Audio content
rm -rf "$build_dir"
# Notification sounds must be PCM in a .caf (RF-503).
afconvert -f caff -d LEI16 App/Resources/Audio/bell.m4a App/Resources/Audio/bell.caf
