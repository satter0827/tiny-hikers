SWIFT_FILES = Package.swift Sources Tests Tools App

.PHONY: doctor docs format lint test check mac run simulator release device

doctor:
	swift --version
	xcrun swift-format --version
	ruby --version
	xcode-select -p
	@xcrun --find simctl 2>/dev/null || echo "iPhone の検証には Xcode が必要です。"

docs:
	ruby scripts/check_docs.rb
	ruby scripts/test_check_docs.rb

format:
	xcrun swift-format format -i -r $(SWIFT_FILES)

lint:
	xcrun swift-format lint --strict -r $(SWIFT_FILES)
	plutil -lint App/TinyHikers.xcodeproj/project.pbxproj

test:
	sh scripts/test-mac.sh

check: docs lint test mac
	ruby scripts/test_verification.rb

mac:
	sh scripts/build-mac.sh

.PHONY: preview-check
preview-check: mac
	ruby scripts/preview.rb

run: mac
	open 'build/フォトコトコ.app'

simulator release device:
	sh scripts/ios.sh $@
