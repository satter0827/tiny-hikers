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
  if [ "$current" != "$branch" ] || [ "$head" != "$candidate" ] ||
    [ "$remote" != "$(printf '%s\trefs/heads/%s' "$candidate" "$branch")" ]; then
    echo "手元と GitHub の検証候補が一致しません。最新のコミットを確認してください。" >&2
    exit 1
  fi
}

verify_signature() {
  # Require an Apple-issued iOS development certificate, including Apple Development.
  codesign --verify --deep --strict \
    -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.2] exists' "$app"
}

case "$action" in
  release)
    xcodebuild "$@" -derivedDataPath .build/derived/release -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
    app=.build/derived/release/Build/Products/Release-iphoneos/TinyHikers.app
    sh scripts/check-package.sh "$app" "$app.dSYM"
    ;;
  device|device-release)
    : "${DEVICE_ID:?Set DEVICE_ID to the paired iPhone identifier}"
    configuration=Debug
    output=.build/derived/device
    if [ "$action" = device-release ]; then
      branch=$(git symbolic-ref --short HEAD)
      candidate=$(git rev-parse HEAD)
      verify_candidate
      configuration=Release
      output=.build/derived/device-release
    fi
    app="$output/Build/Products/$configuration-iphoneos/TinyHikers.app"
    set -- "$@" -derivedDataPath "$output" -destination "platform=iOS,id=$DEVICE_ID" \
      -configuration "$configuration" -allowProvisioningUpdates
    xcodebuild "$@" build
    if ! verify_signature; then
      [ "$action" = device-release ] || exit 1
      echo "署名を確認できないため、実機確認用のRelease版を作り直します。" >&2
      verify_candidate
      xcodebuild "$@" clean build
      verify_signature
    fi
    if [ "$action" = device-release ]; then
      verify_candidate
      echo "実機確認の対象 $current ($candidate)"
    fi
    xcrun devicectl device install app --device "$DEVICE_ID" "$app"
    xcrun devicectl device process launch --device "$DEVICE_ID" com.satter0827.TinyHikers
    ;;
  *) exit 2 ;;
esac
