#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Duffer"
BUNDLE_DIR="$ROOT_DIR/build/${APP_NAME}.app"

# VERSION / BUILD_NUMBER stamp Info.plist (release workflow passes the git tag).
# ARCH_FLAGS="--arch arm64 --arch x86_64" builds a universal binary.
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

BUILD_FLAGS=(-c release --package-path "$ROOT_DIR")
PLAYGROUND="/Applications/Swift Playground.app/Contents/Developer"
if [[ -d "$PLAYGROUND" ]]; then
  # Machines with only CommandLineTools borrow Swift Playground's SDK and SwiftUI macro plugins.
  export DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}"
  BUILD_FLAGS+=(--build-system native
    --sdk "$PLAYGROUND/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
    -Xswiftc -plugin-path -Xswiftc "$PLAYGROUND/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins")
fi
# shellcheck disable=SC2206
BUILD_FLAGS+=(${ARCH_FLAGS:-} ${EXTRA_SWIFT_FLAGS:-})

echo "Building ${APP_NAME} ${VERSION} (release)..."
swift build "${BUILD_FLAGS[@]}"

BIN_PATH="$(swift build "${BUILD_FLAGS[@]}" --show-bin-path)/DufferApp"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: Binary not found at $BIN_PATH"
  exit 1
fi

rm -rf "$BUNDLE_DIR"
mkdir -p "$BUNDLE_DIR/Contents/MacOS"
mkdir -p "$BUNDLE_DIR/Contents/Resources"

cp "$BIN_PATH" "$BUNDLE_DIR/Contents/MacOS/${APP_NAME}"

cat > "$BUNDLE_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Duffer</string>
    <key>CFBundleIdentifier</key>
    <string>com.duffer.filemanager</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleHelpBookFolder</key>
    <string>Duffer.help</string>
    <key>CFBundleHelpBookName</key>
    <string>com.duffer.filemanager.help</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Duffer</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

cp "$ROOT_DIR/Resources/AppIcon.icns" "$BUNDLE_DIR/Contents/Resources/"

# Help Book: copy and build the search index (Help menu > Duffer Help)
cp -R "$ROOT_DIR/Help/Duffer.help" "$BUNDLE_DIR/Contents/Resources/"
HELP_RES="$BUNDLE_DIR/Contents/Resources/Duffer.help/Contents/Resources/en.lproj"
hiutil -Cf "$HELP_RES/search.helpindex" "$HELP_RES"

# Ad-hoc sign so the bundle seals its resources (not notarised; see README).
codesign --force --deep --sign - "$BUNDLE_DIR"

echo "Packaged: $BUNDLE_DIR"
