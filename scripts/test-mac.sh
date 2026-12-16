#!/bin/bash
set -euo pipefail
mkdir -p build

set -- --disable-xctest --enable-code-coverage
developer=$(xcode-select -p)
plugin="$developer/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
if [ "$developer" = /Library/Developer/CommandLineTools ] && [ -f "$plugin" ]; then
  set -- "$@" -Xswiftc -load-plugin-library -Xswiftc "$plugin"
fi
swift test "$@" 2>&1 | tee build/unit.log
ruby scripts/coverage.rb "$(swift test --show-codecov-path)"
