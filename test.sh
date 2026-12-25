#!/usr/bin/env bash
# Roda os testes sem Xcode. O Swift Testing vem nas Command Line Tools, mas o swift test não o acha sozinho.
set -euo pipefail
cd "$(dirname "$0")"
TOOLS="$(xcode-select -p)"
if [ -d "$TOOLS/Library/Developer/Frameworks/Testing.framework" ]; then
  F="$TOOLS/Library/Developer/Frameworks"; L="$TOOLS/Library/Developer/usr/lib"
  exec swift test -Xswiftc "-F$F" -Xlinker "-F$F" -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L" "$@"
fi
exec swift test "$@"
