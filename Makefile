.DEFAULT_GOAL := help
.PHONY: help build release test run app open dist icon clean resolve

# Release version: VERSION=1.2.3 make dist, else the latest git tag, else 0.1.0.
export VERSION ?= $(or $(shell git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//'),0.1.0)

# App builds reuse scripts/bundle.sh's overrides (CommandLineTools lacks the SwiftUI macro plugin).
# Tests must use the default toolchain: the override lacks the Testing module.
PLAYGROUND := /Applications/Swift Playground.app/Contents/Developer
SDK        := $(PLAYGROUND)/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk
PLUGINS    := $(PLAYGROUND)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins
APP_FLAGS  := --build-system native --sdk "$(SDK)" -Xswiftc -plugin-path -Xswiftc "$(PLUGINS)"

help: ## Show this help
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / {printf "  \033[36m%-10s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

build: ## Debug build of the whole package (app + core)
	swift build $(APP_FLAGS)

release: ## Release build of the whole package
	swift build -c release $(APP_FLAGS)

test: ## Run DufferCore tests
	swift build --target DufferCoreTests
	swift test --skip-build

run: ## Build and launch the app binary from the debug build
	swift run $(APP_FLAGS) DufferApp

app: ## Package build/Duffer.app (release)
	./scripts/bundle.sh

open: app ## Package and open build/Duffer.app
	open build/Duffer.app

dist: app ## Package dist/Duffer-<version>.dmg, .zip and SHA256SUMS
	rm -rf dist .build/dmg && mkdir -p dist .build/dmg
	cp -R build/Duffer.app .build/dmg/ && ln -s /Applications .build/dmg/Applications
	hdiutil create -volname Duffer -srcfolder .build/dmg -ov -format UDZO dist/Duffer-$(VERSION).dmg
	ditto -c -k --sequesterRsrc --keepParent build/Duffer.app dist/Duffer-$(VERSION).zip
	cd dist && shasum -a 256 Duffer-* > SHA256SUMS

icon: ## Regenerate Resources/AppIcon.icns from scripts/make_icon.swift
	swiftc -O scripts/make_icon.swift -o .build/make_icon
	rm -rf .build/AppIcon.iconset && mkdir -p .build/AppIcon.iconset Resources
	.build/make_icon .build/icon_1024.png
	for s in 16 32 128 256 512; do \
		sips -z $$s $$s .build/icon_1024.png --out .build/AppIcon.iconset/icon_$${s}x$${s}.png >/dev/null; \
		sips -z $$((s*2)) $$((s*2)) .build/icon_1024.png --out .build/AppIcon.iconset/icon_$${s}x$${s}@2x.png >/dev/null; \
	done
	iconutil -c icns .build/AppIcon.iconset -o Resources/AppIcon.icns

resolve: ## Resolve package dependencies
	swift package resolve

clean: ## Remove .build and build/
	swift package clean
	rm -rf .build build
