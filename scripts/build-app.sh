#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUTPUT_DIR="$ROOT_DIR/dist"
APP_DIR="$OUTPUT_DIR/TimeTracker.app"

mkdir -p "$ROOT_DIR/.home" "$ROOT_DIR/.cache"
HOME="$ROOT_DIR/.home" XDG_CACHE_HOME="$ROOT_DIR/.cache" swift build --configuration release --disable-sandbox

BINARY_PATH="$ROOT_DIR/.build/release/TimeTracker"
if [[ ! -f "$BINARY_PATH" ]]; then
  echo "Release binary not found: $BINARY_PATH" >&2
  exit 1
fi

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BINARY_PATH" "$APP_DIR/Contents/MacOS/TimeTracker"
chmod +x "$APP_DIR/Contents/MacOS/TimeTracker"

cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>TimeTracker</string>
  <key>CFBundleIdentifier</key>
  <string>com.local.timetracker</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>TimeTracker</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
</dict>
</plist>
PLIST

echo "Built app bundle: $APP_DIR"
