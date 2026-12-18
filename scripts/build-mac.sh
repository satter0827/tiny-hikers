#!/bin/sh
set -eu

configuration=${CONFIGURATION:-release}
case "$configuration" in debug|release) ;; *) exit 1 ;; esac
# Native SwiftPM hard-codes the build directory into its resource accessors.
set -- --build-system swiftbuild -c "$configuration"
swift build "$@" --product TinyHikersPreview
bin=$(swift build "$@" --show-bin-path)
products=".build/products/$configuration"
mkdir -p "$products"
# Build a clean bundle. Merging into yesterday's app can sign obsolete resources.
staging=$(mktemp -d "$products/.package.XXXXXXXX")
destination="$products/フォトコトコ.app"
app="$staging/フォトコトコ.app"
cleanup() {
  if [ -d "$staging/previous.app" ] && [ ! -e "$destination" ]; then
    mv "$staging/previous.app" "$destination" || return 1
  fi
  rm -rf "$staging"
}
trap cleanup EXIT
mkdir -p "$app/Contents/MacOS"
cp "$bin/TinyHikersPreview" "$app/Contents/MacOS/TinyHikersPreview"
mkdir -p "$app/Contents/Resources"
cp App/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
plutil -lint "$app/Contents/Resources/PrivacyInfo.xcprivacy"
ditto "$bin/TinyHikers_HikersRendering.bundle" "$app/Contents/Resources/TinyHikers_HikersRendering.bundle"
ditto "$bin/TinyHikers_HikersUI.bundle" "$app/Contents/Resources/TinyHikers_HikersUI.bundle"
for folder in App/*.lproj; do
  ditto "$folder" "$app/Contents/Resources/$(basename "$folder")"
done
icon=App/Assets.xcassets/AppIcon.appiconset/Photokotoko.png
iconset="$staging/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  sips -Z "$size" "$icon" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  sips -Z "$((size * 2))" "$icon" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
version=$(ruby scripts/version.rb name)
build=$(ruby scripts/version.rb build)
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.satter0827.TinyHikers.mac</string>
  <key>CFBundleExecutable</key><string>TinyHikersPreview</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleName</key><string>Photokotoko</string>
  <key>CFBundleDisplayName</key><string>Photokotoko</string>
  <key>CFBundleIconFile</key><string>AppIcon.icns</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPhotoLibraryUsageDescription</key><string>Swipe through the photos you allow to play with your hikers. Your originals stay unchanged.</string>
</dict></plist>
PLIST
/usr/libexec/PlistBuddy -c "Merge App/Location.plist" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
if [ "$configuration" = release ]; then
  executable="$app/Contents/MacOS/TinyHikersPreview"
  if codesign -d "$executable" 2>/dev/null; then codesign --remove-signature "$executable"; fi
  xcrun strip -S "$executable"
  sh scripts/check-package.sh "$app"
fi
sh scripts/check-localizations.sh "$app/Contents/Resources"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [ -e "$destination" ]; then mv "$destination" "$staging/previous.app"; fi
mv "$app" "$destination"
