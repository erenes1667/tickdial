#!/bin/sh
# Runs a command-line mode of the installed app and prints its output, e.g.
#   ./run.sh --list     ./run.sh --join-dry-run
# Goes through `open` so macOS applies the app's own calendar permission.
out="$(mktemp -t tickdial)"
app="$HOME/Applications/Tickdial.app"
[ -d "$app" ] || app="/Applications/Tickdial.app"
open -n -W --stdout "$out" --stderr "$out" "$app" --args "$@"
status=$?
cat "$out"
rm -f "$out"
exit $status
