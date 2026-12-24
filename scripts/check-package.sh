#!/bin/sh
set -eu
app=$1
contents=$app
if [ -d "$app/Contents/MacOS" ]; then contents="$app/Contents"; fi
plist="$contents/Info.plist"
ruby scripts/version.rb verify "$plist"
binary=$(plutil -extract CFBundleExecutable raw "$plist")
if [ "$contents" = "$app" ]; then executable="$app/$binary"; else executable="$contents/MacOS/$binary"; fi
test -x "$executable"
if LC_ALL=C grep -aEq 'TEST_PLAYGROUND|TEST_SKY_DATE|-volatile-world|/(Users|home)/[^/]+/' "$executable"; then
  echo "配布用の実行ファイルに検証用の設定または開発環境のパスが残っています。" >&2
  exit 1
else
  test "$?" -eq 1 || exit 1
fi
if LC_ALL=C grep -aEq \
  -e 'com\.satter0827\.TinyHikers\.diagnostics|Invalid game state|Operation failed' \
  -e 'events\.jsonl|com\.satter0827\.TinyHikers/Diagnostics|UITestDiagnostics|deleteDiagnostics' \
  -e 'Photokotoko-diagnostics\.json' \
  "$executable"; then
  echo "配布用の実行ファイルに開発用の診断処理が残っています。" >&2
  exit 1
else
  test "$?" -eq 1 || exit 1
fi
unexpected=$(find "$app" \( -type f -o -type l \) \( -iname '*.jsonl' -o -iname '*.log' -o -iname 'world.json' \
  -o -iname 'Photokotoko-diagnostics*.json' \
  -o -iname '*.xcconfig' -o -iname '*.p8' -o -iname '*.p12' -o -iname '*.pem' -o -iname '*.profraw' \
  -o -iname '*.key' -o -iname '*.keychain*' -o -iname '.env' -o -iname '.env.*' \) -print)
if [ -n "$unexpected" ]; then
  echo "アプリに不要な記録または開発用のファイルが含まれています。" >&2
  exit 1
fi
if [ "$contents" = "$app" ]; then
  symbols=$2
  xcrun lipo "$executable" -verify_arch arm64
  binary_uuid=$(xcrun dwarfdump --uuid "$executable" | awk '/arm64/ {print $2}')
  symbols_uuid=$(xcrun dwarfdump --uuid "$symbols" | awk '/arm64/ {print $2}')
  if [ -z "$binary_uuid" ] || [ "$binary_uuid" != "$symbols_uuid" ]; then
    echo "実行ファイルとdSYMのUUIDが一致しません。" >&2
    exit 1
  fi
  test "$(plutil -extract CFBundleDisplayName raw "$plist")" = Photokotoko
  test "$(plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw "$plist")" = AppIcon
  test -s "$app/Assets.car"
  plutil -lint "$app/PrivacyInfo.xcprivacy"
  sh scripts/check-localizations.sh "$app"
fi
