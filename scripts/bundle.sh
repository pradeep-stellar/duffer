#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Duffer"
BUNDLE_DIR="$ROOT_DIR/build/${APP_NAME}.app"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}"
SDK_PATH="/Applications/Swift Playground.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
PLUGIN_PATH="/Applications/Swift Playground.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins"

echo "Building ${APP_NAME} (release)..."
swift build -c release ${EXTRA_SWIFT_FLAGS:-} --package-path "$ROOT_DIR" --build-system native --sdk "$SDK_PATH" -Xswiftc -plugin-path -Xswiftc "$PLUGIN_PATH"

BIN_PATH="$ROOT_DIR/.build/release/DufferApp"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: Binary not found at $BIN_PATH"
  exit 1
fi

rm -rf "$BUNDLE_DIR"
mkdir -p "$BUNDLE_DIR/Contents/MacOS"
mkdir -p "$BUNDLE_DIR/Contents/Resources"

cp "$BIN_PATH" "$BUNDLE_DIR/Contents/MacOS/${APP_NAME}"

cat > "$BUNDLE_DIR/Contents/Info.plist" <<'PLIST'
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
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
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

echo "Packaged: $BUNDLE_DIR"
