#!/bin/zsh
# Build TwentyTwenty.app; "install" copies it to /Applications, "release" zips it for GitHub
set -e
cd "$(dirname "$0")"
APP=build/TwentyTwenty.app
VERSION=1.1.1
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Universal binary: Apple Silicon + Intel
BINS=()
for arch in arm64 x86_64; do
  swift build -c release --triple $arch-apple-macosx13.0 --product TwentyTwenty
  BINS+=(".build/$arch-apple-macosx/release/TwentyTwenty")
done
lipo -create "${BINS[@]}" -output "$APP/Contents/MacOS/TwentyTwenty"

swift Tools/make_icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>TwentyTwenty</string>
  <key>CFBundleDisplayName</key><string>20-20-20</string>
  <key>CFBundleIdentifier</key><string>local.twentytwenty.app</string>
  <key>CFBundleExecutable</key><string>TwentyTwenty</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF

codesign --force --deep --sign - "$APP"
echo "Built $APP"

if [[ "$1" == "install" ]]; then
  pkill -x TwentyTwenty 2>/dev/null || true
  rm -rf /Applications/TwentyTwenty.app
  cp -R "$APP" /Applications/
  open /Applications/TwentyTwenty.app
  echo "Installed to /Applications"
fi

if [[ "$1" == "release" ]]; then
  ditto -c -k --keepParent "$APP" build/TwentyTwenty.zip
  echo "Release zip: build/TwentyTwenty.zip"
fi
