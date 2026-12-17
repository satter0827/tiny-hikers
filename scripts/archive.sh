#!/bin/sh
set -eu
umask 077
ruby scripts/distribution.rb
revision=$(git rev-parse HEAD)
verify_main() {
  test "$(git symbolic-ref --short HEAD)" = main &&
    test -z "$(git status --porcelain)" &&
    test "$(git rev-parse HEAD)" = "$revision" &&
    test "$(git ls-remote --exit-code origin refs/heads/main)" = "$(printf '%s\trefs/heads/main' "$revision")" ||
    { echo "検証済みの最新のmainを使用してください。" >&2; exit 1; }
}
verify_main
run=$(ruby scripts/artifacts.rb)
archive="$PWD/$run/Photokotoko.xcarchive"
xcodebuild -project App/TinyHikers.xcodeproj -scheme TinyHikers -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath .build/derived/archive -archivePath "$archive" archive
verify_main
app="$archive/Products/Applications/TinyHikers.app"
sh scripts/check-package.sh "$app" "$archive/dSYMs/TinyHikers.app.dSYM"
codesign --verify --deep --strict "$app"
printf '%s\n' "$revision" > "$run/commit.txt"
echo "配布用アーカイブ $archive ($revision)"
