.DEFAULT_GOAL := help
.PHONY: help build release test run app open icon clean resolve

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
