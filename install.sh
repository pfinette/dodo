#!/usr/bin/env bash

# Build wopr and WOPR.app and install both. The app carries its own copy of wopr,
# so the two always speak the same protocol.
#   wopr      -> ~/.local/bin/wopr
#   WOPR.app  -> /Applications/WOPR.app
# Pass --build-only to stop after assembling target/WOPR.app.

set -euo pipefail
cd "$(dirname "$0")"

echo "==> Building the core"
cargo build --release

echo "==> Building the app"
swift build -c release --package-path mac

APP="target/WOPR.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --package-path mac --show-bin-path)/WOPR" "$APP/Contents/MacOS/WOPR"
cp target/release/wopr "$APP/Contents/Resources/wopr"

VERSION=$(grep -m1 '^version' cli/Cargo.toml | cut -d'"' -f2)
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>WOPR</string>
  <key>CFBundleDisplayName</key><string>WOPR</string>
  <key>CFBundleIdentifier</key><string>local.wopr</string>
  <key>CFBundleExecutable</key><string>WOPR</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc signature. The app is not notarized.
codesign --force --deep --sign - "$APP"
echo "==> Assembled $APP"

[[ "${1:-}" == "--build-only" ]] && exit 0

BIN_DIR="$HOME/.local/bin"
mkdir -p "$BIN_DIR"
install -m 755 target/release/wopr "$BIN_DIR/wopr"
echo "==> Installed $BIN_DIR/wopr"

rm -rf "/Applications/WOPR.app"
cp -R "$APP" /Applications/
echo "==> Installed /Applications/WOPR.app"
