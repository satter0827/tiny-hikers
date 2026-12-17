#!/bin/bash
set -euo pipefail
umask 077
run=$(ruby scripts/artifacts.rb)
echo "検査結果 $run"

set -- --disable-xctest --enable-code-coverage
developer=$(xcode-select -p)
plugin="$developer/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
if [ "$developer" = /Library/Developer/CommandLineTools ] && [ -f "$plugin" ]; then
  set -- "$@" -Xswiftc -load-plugin-library -Xswiftc "$plugin"
fi
swift test "$@" 2>&1 | tee "$run/unit.log"
cp "$(swift test --show-codecov-path)" "$run/coverage.json"
ruby scripts/coverage.rb "$run/coverage.json"
