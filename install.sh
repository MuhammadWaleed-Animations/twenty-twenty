#!/bin/bash
# Installs the latest TwentyTwenty release into /Applications
set -euo pipefail

REPO="MuhammadWaleed-Animations/twenty-twenty"
URL="https://github.com/$REPO/releases/latest/download/TwentyTwenty.zip"
DEST="/Applications"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

[[ "$(uname)" == "Darwin" ]] || { echo "TwentyTwenty only runs on macOS."; exit 1; }

echo "Downloading TwentyTwenty..."
curl -fsSL "$URL" -o "$TMP/TwentyTwenty.zip"
ditto -x -k "$TMP/TwentyTwenty.zip" "$TMP"

pkill -x TwentyTwenty 2>/dev/null || true
if [[ -w "$DEST" ]]; then
  rm -rf "$DEST/TwentyTwenty.app" && cp -R "$TMP/TwentyTwenty.app" "$DEST/"
else
  echo "Admin password needed to write to $DEST"
  sudo rm -rf "$DEST/TwentyTwenty.app" && sudo cp -R "$TMP/TwentyTwenty.app" "$DEST/"
fi

# App is not notarized, so clear the download quarantine flag
xattr -dr com.apple.quarantine "$DEST/TwentyTwenty.app" 2>/dev/null || true

open "$DEST/TwentyTwenty.app"
echo "Installed. Look for the eye icon in your menu bar."
