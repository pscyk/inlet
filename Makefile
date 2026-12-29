SHELL := /bin/bash
BLOOD ?= blood
BIN = .build/Inlet
APP = .build/Inlet.app
.PHONY: app verify test check binary previews smoke dmg benchmark installer-test

app: binary
	tools/package.sh $(BIN) $(APP)

binary:
	mkdir -p .build
	$(BLOOD) build -o $(BIN)

test:
	$(BLOOD) test --engine native
	tests/run-native.sh

check:
	$(BLOOD) check
	$(BLOOD) lint
	xcrun clang -fobjc-arc -mmacosx-version-min=15.0 -Wall -Wextra -Werror -fsyntax-only native/*.m
	plutil -lint Info.plist tools/release.entitlements
	bash -n tools/package.sh
	bash -n tools/media-adapter.sh
	bash -n tools/dmg.sh
	bash -n tools/release.sh
	bash -n tests/smoke-package.sh
	bash -n tests/benchmark-playback.sh

previews: app
	mkdir -p .build/previews
	$(APP)/Contents/MacOS/Inlet --preview "$(CURDIR)/.build/previews"
	test -s .build/previews/today.png
	test -s .build/previews/settings.png

verify: test check previews
	codesign --verify --strict --deep $(APP)
	test "$$(lipo -archs $(BIN))" = arm64
	tests/smoke-package.sh $(APP)

smoke: app
	$(APP)/Contents/MacOS/Inlet --smoke-test

# Use a fresh destination. A pre-existing DMG can be a signed release.
DMG ?= .build/Inlet.dmg
dmg: app
	tools/dmg.sh $(APP) "$(DMG)"

benchmark:
	BLOOD="$(BLOOD)" tests/benchmark-playback.sh

installer-test: dmg
	tests/smoke-package.sh "$(DMG)"
