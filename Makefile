SDKROOT ?= $(shell xcrun --sdk macosx --show-sdk-path)
APPS := ExternalCtrlTap NumPilot
.PHONY: all test run $(APPS)
all: $(APPS)

$(APPS):
	mkdir -p build/$@.app/Contents/MacOS
	plutil -lint $@/Info.plist
	cp $@/Info.plist build/$@.app/Contents/
	xcrun clang -isysroot "$(SDKROOT)" -fobjc-arc -O2 -Wall -framework Cocoa -framework Carbon -framework IOKit $@/main.m -o build/$@.app/Contents/MacOS/$@
	codesign --force --sign - build/$@.app

test: all
	@set -e; for name in $(APPS); do \
		codesign --verify --strict build/$$name.app; \
		build/$$name.app/Contents/MacOS/$$name test; \
	done
	/bin/zsh -n scripts/modifiers.zsh
	python3 scripts/test_mapping.py
	python3 -B scripts/test_modifiers.py
run:
	open build/ExternalCtrlTap.app
	open build/NumPilot.app
