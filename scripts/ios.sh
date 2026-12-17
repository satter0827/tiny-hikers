#!/bin/sh
set -eu

action=$1
set -- -project App/TinyHikers.xcodeproj -scheme TinyHikers
if [ "$action" = simulator ]; then
  exec ruby "$(dirname "$0")/simulator.rb" "$@"
fi

verify_candidate() {
  current=$(git symbolic-ref --short HEAD)
  case "$current" in
    release/*/*) echo "release/ の下に候補名を1つ指定してください。" >&2; exit 1 ;;
    release/*) ;;
    *) echo "実機確認には release/ で始まるブランチを使ってください。" >&2; exit 1 ;;
  esac
  changes=$(git status --porcelain --untracked-files=normal)
  if [ -n "$changes" ]; then
    echo "未コミットの変更があります。検証候補だけを含む作業場所を使ってください。" >&2
    exit 1
  fi
  head=$(git rev-parse HEAD)
  remote=$(git ls-remote --exit-code origin "refs/heads/$current")
  if [ "$head" != "$candidate" ] || [ "${remote%%[[:space:]]*}" != "$candidate" ]; then
    echo "手元と GitHub の検証候補が一致しません。最新のコミットを確認してください。" >&2
    exit 1
  fi
}

case "$action" in
  release)
    xcodebuild "$@" -derivedDataPath build/ios -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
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
  device|device-release)
    : "${DEVICE_ID:?Set DEVICE_ID to the paired iPhone identifier}"
    configuration=Debug
    output=build/ios
    if [ "$action" = device-release ]; then
      candidate=$(git rev-parse HEAD)
      verify_candidate
      configuration=Release
      output=build/device-release
    fi
    xcodebuild "$@" -derivedDataPath "$output" -destination "platform=iOS,id=$DEVICE_ID" \
      -configuration "$configuration" -allowProvisioningUpdates build
    if [ "$action" = device-release ]; then
      verify_candidate
      echo "実機確認の対象 $current ($candidate)"
    fi
    xcrun devicectl device install app --device "$DEVICE_ID" "$output/Build/Products/$configuration-iphoneos/TinyHikers.app"
    xcrun devicectl device process launch --device "$DEVICE_ID" com.satter0827.TinyHikers
    ;;
  *) exit 2 ;;
esac
