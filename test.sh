#!/bin/sh
# Unit tests. Command Line Tools ship Swift Testing outside the default search paths,
# so they need extra flags; a full Xcode does not.
set -e
cd "$(dirname "$0")"
CLT=/Library/Developer/CommandLineTools/Library/Developer
if [ "$(xcode-select -p)" = /Library/Developer/CommandLineTools ] && [ -d "$CLT/Frameworks" ]; then
  exec swift test --build-system native \
    -Xswiftc -F -Xswiftc "$CLT/Frameworks" -Xlinker -F -Xlinker "$CLT/Frameworks" \
    -Xlinker -rpath -Xlinker "$CLT/Frameworks" -Xlinker -rpath -Xlinker "$CLT/usr/lib" "$@"
fi
exec swift test "$@"
