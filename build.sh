#!/bin/sh
# Builds Tickdial.app for Apple silicon and Intel and signs it ad hoc.
#   ./build.sh              dist/Tickdial.app
#   ./build.sh --zip        also dist/Tickdial.zip, the release download
#   ./build.sh --install    copy to ~/Applications and (re)launch it
set -e
cd "$(dirname "$0")"

# Command Line Tools without Xcode can only use the native build system.
flags=""
[ "$(xcode-select -p)" = /Library/Developer/CommandLineTools ] && flags="--build-system native"

bins=""
for arch in arm64 x86_64; do
  swift build $flags -c release --triple "$arch-apple-macosx15.0" --scratch-path ".build/$arch"
  bins="$bins $(swift build $flags -c release --triple "$arch-apple-macosx15.0" --scratch-path ".build/$arch" --show-bin-path)/Tickdial"
done

app="dist/Tickdial.app"
rm -rf dist
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create $bins -output "$app/Contents/MacOS/Tickdial"
strip -S -x "$app/Contents/MacOS/Tickdial"   # no debug paths in the shipped binary
cp Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

case "$1" in
  --install)
    # Your own build: the identity is pinned to the bundle ID, so a rebuild keeps the
    # calendar permission you already gave. Release downloads are not signed this way.
    codesign --force --sign - -r='designated => identifier "io.github.erenes1667.tickdial"' "$app"
    target="$HOME/Applications/Tickdial.app"
    mkdir -p "$HOME/Applications"
    pkill -x Tickdial 2>/dev/null && sleep 1 || true
    rm -rf "$target"
    ditto "$app" "$target"
    open "$target"
    echo "Installed and running: $target"
    ;;
  --zip)
    codesign --force --sign - "$app"
    ditto -c -k --norsrc --noextattr --keepParent "$app" dist/Tickdial.zip
    echo "dist/Tickdial.zip"
    ;;
  *)
    codesign --force --sign - "$app"
    echo "$app"
    ;;
esac
