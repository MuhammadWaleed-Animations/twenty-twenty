#!/bin/zsh
# Run the test suite; adds Swift Testing paths when only Command Line Tools are installed
set -e
cd "$(dirname "$0")"
DEV="$(xcode-select -p)"
if [[ "$DEV" == *CommandLineTools* ]]; then
  F="$DEV/Library/Developer/Frameworks" L="$DEV/Library/Developer/usr/lib"
  swift test -Xswiftc -F -Xswiftc "$F" -Xlinker -F -Xlinker "$F" -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L" "$@"
else
  swift test "$@"
fi
