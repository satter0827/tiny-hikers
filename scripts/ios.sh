#!/bin/sh
set -eu

action=$1
set -- -project App/TinyHikers.xcodeproj -scheme TinyHikers -derivedDataPath build/ios
case "$action" in
  simulator)
    device=$(xcrun simctl list devices available -j | ruby -rjson -e '
      runtimes = JSON.parse(STDIN.read).fetch("devices").select { |key, _| key.include?(".iOS-") }
      phones = runtimes.sort_by { |id, _| id.scan(/\d+/).map(&:to_i) }.reverse.flat_map(&:last)
      id = ENV["SIMULATOR_ID"].to_s
      phone = phones.find { |d| id.empty? ? d["name"].start_with?("iPhone") : d["udid"] == id }
      abort "No matching iOS Simulator available" unless phone
      puts [phone.fetch("udid"), phone.fetch("state")].join(" ")
    ')
    id=${device%% *}
    # Keep the simulator accessible until the test history has been copied.
    if test "${device#* }" = Shutdown && xcrun simctl boot "$id"; then
      trap 'xcrun simctl shutdown "$id" >/dev/null 2>&1 || true' EXIT
    fi
    mkdir -p build
    touch build/ui-start
    status=0
    xcodebuild "$@" -destination "platform=iOS Simulator,id=$id" -parallel-testing-enabled NO test || status=$?
    # Only read the isolated test history. Preserve the original xcodebuild status on failure.
    if root=$(xcrun simctl get_app_container "$id" com.satter0827.TinyHikers data); then
      history="$root/Library/Application Support/com.satter0827.TinyHikers/UITestDiagnostics/events.jsonl"
      if test "$history" -nt build/ui-start; then
        install -m 600 "$history" build/ui-events.jsonl || echo "UI diagnostics unavailable" >&2
      fi
    fi
    exit "$status"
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
