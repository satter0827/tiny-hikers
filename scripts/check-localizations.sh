#!/bin/sh
set -eu

resources=$1
plist="$resources/Info.plist"
location_key=NSLocationWhenInUseUsageDescription
if [ ! -f "$plist" ]; then
  plist="$resources/../Info.plist"
  location_key=NSLocationUsageDescription
fi
check_description() {
  value=$(plutil -extract "$1" raw -expect string "$2")
  test -n "$value"
}
test "$(plutil -extract NSLocationDefaultAccuracyReduced raw "$plist")" = true
check_description "$location_key" "$plist"
ui="$resources/TinyHikers_HikersUI.bundle"
if [ -d "$ui/Contents/Resources" ]; then ui="$ui/Contents/Resources"; fi
cmp Sources/HikersUI/Resources/Publication.json "$ui/Publication.json"
check_description NSPhotoLibraryUsageDescription "$plist"
if [ "$resources" = "$(dirname "$plist")" ]; then
  check_description NSPhotoLibraryAddUsageDescription "$plist"
fi
for source in App/*.lproj; do
  language=$(basename "$source")
  info="$resources/$language/InfoPlist.strings"
  strings="$ui/$language/Localizable.strings"
  # SwiftPM normalizes the case of language tags in command-line builds.
  if [ ! -f "$strings" ]; then
    strings="$ui/$(echo "$language" | tr '[:upper:]' '[:lower:]')/Localizable.strings"
  fi
  plutil -lint "$info" "$strings" "${strings}dict"
  check_description NSPhotoLibraryUsageDescription "$info"
  check_description NSPhotoLibraryAddUsageDescription "$info"
  check_description "$location_key" "$info"
  test "$(plutil -extract CFBundleDisplayName raw "$info")" = "$(plutil -extract CFBundleDisplayName raw "$source/InfoPlist.strings")"
done
