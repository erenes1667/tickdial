#!/bin/sh
# Rebuilds the screenshots, the demo GIF and the film in docs/media from the made-up day
# in Sources/Tickdial/Demo.swift. Needs ffmpeg for the GIF and film. Reads no calendar.
set -e
cd "$(dirname "$0")/.."
flags=""
[ "$(xcode-select -p)" = /Library/Developer/CommandLineTools ] && flags="--build-system native"
swift build $flags -c release
tmp="$(mktemp -d)"
TZ=UTC "$(swift build $flags -c release --show-bin-path)/Tickdial" --render "$tmp" \
  -AppleLanguages '(en)' -AppleLocale en_US
mkdir -p docs/media
for f in demo.gif motion.mp4 pop.gif pop.mp4 panel-dark.png panel-light.png panel-last-minutes-dark.png \
         panel-during-dark.png panel-during-light.png menubar-dark.png menubar-light.png settings-dark.png; do
  cp "$tmp/$f" docs/media/
done
ffmpeg -y -loglevel error -ss 2.6 -i docs/media/motion.mp4 -frames:v 1 -q:v 4 -map_metadata -1 docs/media/poster.jpg
echo "All renders: $tmp"
ls -la docs/media
