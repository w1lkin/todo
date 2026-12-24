#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MACOS_DIR="$ROOT/macOS"
cd "$MACOS_DIR"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
cd "$ROOT"
APP_DIR="$ROOT/macOS/Todo.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
swift "$ROOT/scripts/make-icon.swift" "$ROOT/.icon-build"
iconutil -c icns "$ROOT/.icon-build/AppIcon.iconset" -o "$APP_DIR/Contents/Resources/AppIcon.icns"
rm -rf "$ROOT/.icon-build"
cp "$BIN_DIR/Todo" "$APP_DIR/Contents/MacOS/Todo"
cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Todo</string>
  <key>CFBundleDisplayName</key><string>Todo</string>
  <key>CFBundleIdentifier</key><string>local.welkin.todo</string>
  <key>CFBundleExecutable</key><string>Todo</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>0.0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
codesign --force --deep --sign - "$APP_DIR"
echo "Built $APP_DIR"
