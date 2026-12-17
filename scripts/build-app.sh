#!/bin/bash
# Builds "Trailhead.app" into ./build with Command Line Tools only (no Xcode).
#   ./scripts/build-app.sh            build
#   ./scripts/build-app.sh --install  build and copy to ~/Applications
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP="build/Trailhead.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Trailhead "$APP/Contents/MacOS/Trailhead"

# App icon (drawn once, then reused)
if [ ! -f build/AppIcon.icns ]; then
  rm -rf build/AppIcon.iconset
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Trailhead</string>
  <key>CFBundleDisplayName</key><string>Trailhead</string>
  <key>CFBundleExecutable</key><string>Trailhead</string>
  <key>CFBundleIdentifier</key><string>local.trailhead</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.travel</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null
echo "Built: $APP"

if [ "${1:-}" = "--install" ]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Trailhead.app"
  cp -R "$APP" "$HOME/Applications/"
  echo "Installed: ~/Applications/Trailhead.app"
fi
