#!/bin/zsh
# Build TwentyTwenty.app; pass "install" to copy it into /Applications and launch it
set -e
cd "$(dirname "$0")"
APP=build/TwentyTwenty.app
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 -target arm64-apple-macos13.0 Sources/main.swift -o "$APP/Contents/MacOS/TwentyTwenty"

swift Tools/make_icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>TwentyTwenty</string>
  <key>CFBundleDisplayName</key><string>20-20-20</string>
  <key>CFBundleIdentifier</key><string>local.twentytwenty.app</string>
  <key>CFBundleExecutable</key><string>TwentyTwenty</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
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
