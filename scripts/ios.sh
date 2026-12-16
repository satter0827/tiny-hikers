#!/bin/sh
set -eu

action=$1
set -- -project App/TinyHikers.xcodeproj -scheme TinyHikers -derivedDataPath build/ios
case "$action" in
  simulator)
    id=${SIMULATOR_ID:-$(xcrun simctl list devices available -j | ruby -rjson -e '
      runtimes = JSON.parse(STDIN.read).fetch("devices").select { |key, _| key.include?(".iOS-") }
      phones = runtimes.sort_by { |id, _| id.scan(/\d+/).map(&:to_i) }.reverse.flat_map(&:last)
      phone = phones.find { |device| device["name"].start_with?("iPhone") }
      abort "Install an iOS Simulator runtime in Xcode" unless phone
      puts phone.fetch("udid")
    ')}
    xcodebuild "$@" -destination "platform=iOS Simulator,id=$id" -parallel-testing-enabled NO test
    ;;
  release)
    xcodebuild "$@" -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
    app=build/ios/Build/Products/Release-iphoneos/TinyHikers.app
    xcrun lipo "$app/TinyHikers" -verify_arch arm64
    plutil -extract NSPhotoLibraryAddUsageDescription raw "$app/Info.plist"
    test "$(plutil -extract CFBundleDisplayName raw "$app/Info.plist")" = "Photokotoko"
    sh scripts/check-localizations.sh "$app"
    test "$(plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw "$app/Info.plist")" = "AppIcon"
    test -s "$app/Assets.car"
    ;;
  device)
    : "${DEVICE_ID:?Set DEVICE_ID to the paired iPhone identifier}"
    xcodebuild "$@" -destination "platform=iOS,id=$DEVICE_ID" -configuration Debug -allowProvisioningUpdates build
    xcrun devicectl device install app --device "$DEVICE_ID" build/ios/Build/Products/Debug-iphoneos/TinyHikers.app
    xcrun devicectl device process launch --device "$DEVICE_ID" com.satter0827.TinyHikers
    ;;
  *) exit 2 ;;
esac
