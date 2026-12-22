#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="${1:-release}"
SCRATCH_PATH="${SCRATCH_PATH:-/tmp/ganmacro-build}"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/clang-cache}"

echo "Building PermLaunch ($CONFIG)..."
swift build -c "$CONFIG" --disable-sandbox --scratch-path "$SCRATCH_PATH" --product PermLaunch

BIN_PATH="$(swift build -c "$CONFIG" --disable-sandbox --scratch-path "$SCRATCH_PATH" --show-bin-path)/PermLaunch"
APP_DIR="$ROOT_DIR/build/PermLaunch.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/PermLaunch"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

# Ad-hoc sign so macOS Bluetooth & Accessibility permissions associate with the bundle ID
codesign --force --deep --sign - "$APP_DIR"

echo "Built $APP_DIR"
