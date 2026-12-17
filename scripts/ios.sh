#!/bin/sh
set -eu

action=$1
set -- -project App/TinyHikers.xcodeproj -scheme TinyHikers
if [ "$action" = simulator ]; then
  exec ruby "$(dirname "$0")/simulator.rb" "$@"
fi

set -- "$@" -derivedDataPath build/ios
case "$action" in
  release)
    xcodebuild "$@" -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
    app=build/ios/Build/Products/Release-iphoneos/TinyHikers.app
    xcrun lipo "$app/TinyHikers" -verify_arch arm64
    plutil -extract NSPhotoLibraryUsageDescription raw "$app/Info.plist"
    plutil -extract NSPhotoLibraryAddUsageDescription raw "$app/Info.plist"
    test "$(plutil -extract CFBundleDisplayName raw "$app/Info.plist")" = "Photokotoko"
    sh scripts/check-localizations.sh "$app"
    test "$(plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw "$app/Info.plist")" = "AppIcon"
    test -s "$app/Assets.car"
    plutil -lint "$app/PrivacyInfo.xcprivacy"
    binary=$(xcrun dwarfdump --uuid "$app/TinyHikers" | awk '/arm64/ {print $2}')
    symbols=$(xcrun dwarfdump --uuid "$app.dSYM" | awk '/arm64/ {print $2}')
    test -n "$binary" && test "$binary" = "$symbols" || exit 1
    ;;
  device)
    : "${DEVICE_ID:?Set DEVICE_ID to the paired iPhone identifier}"
    xcodebuild "$@" -destination "platform=iOS,id=$DEVICE_ID" -configuration Debug -allowProvisioningUpdates build
    xcrun devicectl device install app --device "$DEVICE_ID" build/ios/Build/Products/Debug-iphoneos/TinyHikers.app
    xcrun devicectl device process launch --device "$DEVICE_ID" com.satter0827.TinyHikers
    ;;
  *) exit 2 ;;
esac
