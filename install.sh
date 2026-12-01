#!/usr/bin/env bash

# Build doit and Doit.app and install both. The app carries its own copy of doit,
# so the two always speak the same protocol.
#   doit      -> ~/.local/bin/doit
#   Doit.app  -> /Applications/Werkzeuge/Doit.app
# Pass --build-only to stop after assembling target/bundle.noindex/Doit.app.
# Pass --zip to also write target/Doit-<version>-arm64.zip for a GitHub release, then stop.

set -euo pipefail
cd "$(dirname "$0")"

echo "==> Building the core"
cargo build --release

echo "==> Building the app"
swift build -c release --package-path mac

# Assembled in a .noindex folder, so Spotlight and Alfred don't list a second copy.
APP="target/bundle.noindex/Doit.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --package-path mac --show-bin-path)/Doit" "$APP/Contents/MacOS/Doit"
cp target/release/doit "$APP/Contents/Resources/doit"
cp LICENSE THIRD_PARTY_LICENSES "$APP/Contents/Resources/"

# Icon: 1024 px PNG -> .icns. scripts/icon.py draws the PNG.
ICONSET="target/Doit.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size mac/assets/icon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) mac/assets/icon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Doit.icns"
rm -rf "$ICONSET"

VERSION=$(grep -m1 '^version' cli/Cargo.toml | cut -d'"' -f2)
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Doit</string>
  <key>CFBundleDisplayName</key><string>Doit</string>
  <key>CFBundleIdentifier</key><string>local.doit</string>
  <key>CFBundleExecutable</key><string>Doit</string>
  <key>CFBundleIconFile</key><string>Doit</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSRemindersFullAccessUsageDescription</key><string>Doit imports phone captures from the Doit list in Reminders, then deletes them.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature. The app is not notarized.
codesign --force --deep --sign - "$APP"
echo "==> Assembled $APP"

[[ "${1:-}" == "--build-only" ]] && exit 0
if [[ "${1:-}" == "--zip" ]]; then
  ZIP="target/Doit-${VERSION}-arm64.zip"
  rm -f "$ZIP"
  ditto -c -k --norsrc --noextattr --keepParent "$APP" "$ZIP"
  echo "==> Wrote $ZIP"
  exit 0
fi

# A running copy would keep the old app talking to the new core, and would hold the database open.
if pgrep -xq Doit; then
  osascript -e 'quit app "Doit"'
  for _ in {1..50}; do pgrep -xq Doit || break; sleep 0.2; done
  if pgrep -xq Doit; then echo "Doit didn't quit. Quit it and rerun." >&2; exit 1; fi
fi

BIN_DIR="$HOME/.local/bin"
mkdir -p "$BIN_DIR"
install -m 755 target/release/doit "$BIN_DIR/doit"
echo "==> Installed $BIN_DIR/doit"

APPS_DIR="${APPS_DIR:-/Applications/Werkzeuge}"
mkdir -p "$APPS_DIR"
rm -rf "$APPS_DIR/Doit.app"
cp -R "$APP" "$APPS_DIR/"
echo "==> Installed $APPS_DIR/Doit.app"
