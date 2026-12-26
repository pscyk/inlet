SHELL := /bin/bash
BLOOD ?= blood
BIN = build/Inlet
APP = build/Inlet.app
.PHONY: app verify test check binary previews smoke

app: binary
	tools/package.sh $(BIN) $(APP)

binary:
	mkdir -p build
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
	bash -n tools/release.sh

previews: app
	mkdir -p build/previews
	$(APP)/Contents/MacOS/Inlet --preview "$(CURDIR)/build/previews"
	test -s build/previews/today.png
	test -s build/previews/settings.png

verify: test check previews
	codesign --verify --strict --deep $(APP)
	test "$$(lipo -archs $(BIN))" = arm64

smoke: app
	$(APP)/Contents/MacOS/Inlet --smoke-test
