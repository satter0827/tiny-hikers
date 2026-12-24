SWIFT_FILES = Package.swift Sources Tests Tools App

.PHONY: doctor docs format lint test test-release check mac run simulator release device device-release logs diagnose diagnose-simulator diagnose-device diagnose-test

doctor:
	sw_vers
	swift --version
	xcrun swift-format --version
	ruby --version
	xcode-select -p
	@if xcrun --find simctl 2>/dev/null; then xcodebuild -version; else echo "iPhone の検証には Xcode が必要です。"; fi

docs:
	ruby scripts/check_docs.rb
	ruby scripts/test_check_docs.rb

format:
	xcrun swift-format format -i -r $(SWIFT_FILES)

lint:
	xcrun swift-format lint --strict -r $(SWIFT_FILES)
	plutil -lint App/TinyHikers.xcodeproj/project.pbxproj

test:
	bash scripts/test-mac.sh

# Use the same build system as the packaged Mac app, independent of SwiftPM defaults.
test-release:
	swift test --build-system swiftbuild -c release --disable-xctest

check: docs lint test mac test-release
	ruby scripts/version.rb check
	ruby scripts/test_release.rb
	ruby scripts/test_verification.rb

mac:
	sh scripts/build-mac.sh

.PHONY: preview-check
preview-check:
	CONFIGURATION=debug sh scripts/build-mac.sh
	ruby scripts/preview.rb

run: mac
	open '.build/products/release/フォトコトコ.app'

simulator release device device-release:
	sh scripts/ios.sh $@

logs:
	/usr/bin/log stream --level debug --style compact --predicate 'subsystem == "com.satter0827.TinyHikers"'

diagnose:
	ruby scripts/diagnose.rb mac

diagnose-simulator diagnose-device diagnose-test:
	ruby scripts/diagnose.rb $(@:diagnose-%=%)

.PHONY: prepare-release distribution-check archive
prepare-release:
	ruby scripts/version.rb prepare

distribution-check:
	ruby scripts/distribution.rb

archive:
	sh scripts/archive.sh
