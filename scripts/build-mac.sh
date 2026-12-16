#!/bin/sh
set -eu

configuration=${CONFIGURATION:-release}
swift build -c "$configuration" --product TinyHikersPreview
bin=$(swift build -c "$configuration" --show-bin-path)
app="build/Tiny Hikers.app"
mkdir -p "$app/Contents/MacOS"
cp "$bin/TinyHikersPreview" "$app/Contents/MacOS/TinyHikersPreview"
mkdir -p "$app/Contents/Resources"
ditto "$bin/TinyHikers_HikersRendering.bundle" "$app/Contents/Resources/TinyHikers_HikersRendering.bundle"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.satter0827.TinyHikers.mac</string>
  <key>CFBundleExecutable</key><string>TinyHikersPreview</string>
  <key>CFBundleName</key><string>ちいさな登山隊</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
