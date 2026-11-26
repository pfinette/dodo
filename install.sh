#!/usr/bin/env bash

# Build doit and do.app and install both. The app carries its own copy of doit,
# so the two always speak the same protocol.
#   doit       -> ~/.local/bin/doit
#   do.app  -> /Applications/Werkzeuge/do.app
# Pass --build-only to stop after assembling target/do.app.

set -euo pipefail
cd "$(dirname "$0")"

echo "==> Building the core"
cargo build --release

echo "==> Building the app"
swift build -c release --package-path mac

APP="target/do.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --package-path mac --show-bin-path)/DoApp" "$APP/Contents/MacOS/do"
cp target/release/doit "$APP/Contents/Resources/doit"

# Icon: 1024 px PNG -> .icns. scripts/icon.py draws the PNG.
ICONSET="target/do.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size mac/assets/icon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) mac/assets/icon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/do.icns"
rm -rf "$ICONSET"

VERSION=$(grep -m1 '^version' cli/Cargo.toml | cut -d'"' -f2)
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>do</string>
  <key>CFBundleDisplayName</key><string>do</string>
  <key>CFBundleIdentifier</key><string>local.do</string>
  <key>CFBundleExecutable</key><string>do</string>
  <key>CFBundleIconFile</key><string>do</string>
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

# A running copy would keep the old app talking to the new core, and would hold the database open.
if pgrep -xq do; then
  osascript -e 'quit app "do"'
  for _ in {1..50}; do pgrep -xq do || break; sleep 0.2; done
  if pgrep -xq do; then echo "do didn't quit. Quit it and rerun." >&2; exit 1; fi
fi

BIN_DIR="$HOME/.local/bin"
mkdir -p "$BIN_DIR"
install -m 755 target/release/doit "$BIN_DIR/doit"
echo "==> Installed $BIN_DIR/doit"

APPS_DIR="${APPS_DIR:-/Applications/Werkzeuge}"
mkdir -p "$APPS_DIR"
rm -rf "$APPS_DIR/do.app"
cp -R "$APP" "$APPS_DIR/"
echo "==> Installed $APPS_DIR/do.app"
