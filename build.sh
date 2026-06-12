#!/usr/bin/env bash
set -euo pipefail

APP_NAME="KeyShort"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
MODULE_CACHE_DIR="$BUILD_DIR/ModuleCache"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$MODULE_CACHE_DIR"

swiftc \
  -O \
  -sdk "$SDK_PATH" \
  -target arm64-apple-macos12.0 \
  -module-cache-path "$MODULE_CACHE_DIR" \
  -Xcc -fmodules-cache-path="$MODULE_CACHE_DIR" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework CoreGraphics \
  "$ROOT_DIR/src/KeyShort.swift" \
  -o "$MACOS_DIR/$APP_NAME"

cp "$ROOT_DIR/src/Info.plist" "$CONTENTS_DIR/Info.plist"
chmod +x "$MACOS_DIR/$APP_NAME"

SIGN_IDENTITY="${KEYSHORT_CODESIGN_IDENTITY:--}"
codesign \
  --force \
  --deep \
  --sign "$SIGN_IDENTITY" \
  --identifier local.keyshort.KeyShort \
  --requirements '=designated => identifier "local.keyshort.KeyShort"' \
  "$APP_DIR" >/dev/null

echo "$APP_DIR"
