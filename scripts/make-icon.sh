#!/bin/sh
# Draws Resources/AppIcon.icns from the icon in Sources/Tickdial/Icon.swift.
set -e
cd "$(dirname "$0")/.."
# Command Line Tools without Xcode can only use the native build system.
flags=""
[ "$(xcode-select -p)" = /Library/Developer/CommandLineTools ] && flags="--build-system native"
swift build $flags
tmp="$(mktemp -d)"
set_dir="$tmp/AppIcon.iconset"
mkdir -p "$set_dir"
"$(swift build $flags --show-bin-path)/Tickdial" --icon "$tmp/icon.png"
for size in 16 32 128 256 512; do
  sips -z $size $size "$tmp/icon.png" --out "$set_dir/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z $double $double "$tmp/icon.png" --out "$set_dir/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$set_dir" -o Resources/AppIcon.icns
cp "$set_dir/icon_256x256.png" docs/media/icon.png
rm -rf "$tmp"
echo "Resources/AppIcon.icns"
