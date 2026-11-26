#!/usr/bin/env bash

# Build al1 and AL 1.app and install both. The app carries its own copy of al1,
# so the two always speak the same protocol.
#   al1       -> ~/.local/bin/al1
#   AL 1.app  -> /Applications/AL 1.app
# Pass --build-only to stop after assembling target/AL 1.app.

set -euo pipefail
cd "$(dirname "$0")"

echo "==> Building the core"
cargo build --release

echo "==> Building the app"
swift build -c release --package-path mac

APP="target/AL 1.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --package-path mac --show-bin-path)/AL1" "$APP/Contents/MacOS/AL1"
cp target/release/al1 "$APP/Contents/Resources/al1"

# Icon: 1024 px PNG -> .icns. scripts/icon.py draws the PNG.
ICONSET="target/AL1.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size mac/assets/icon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) mac/assets/icon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AL1.icns"
rm -rf "$ICONSET"

VERSION=$(grep -m1 '^version' cli/Cargo.toml | cut -d'"' -f2)
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>AL 1</string>
  <key>CFBundleDisplayName</key><string>AL 1</string>
  <key>CFBundleIdentifier</key><string>local.al1</string>
  <key>CFBundleExecutable</key><string>AL1</string>
  <key>CFBundleIconFile</key><string>AL1</string>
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
quit_app() {
  if pgrep -xq "$1"; then
    osascript -e "quit app \"$2\""
    while pgrep -xq "$1"; do sleep 0.2; done
  fi
}
quit_app AL1 "AL 1"
quit_app WOPR WOPR

# One-time move from the WOPR install: data, settings, binary and app. Safe to rerun.
OLD="$HOME/.config/wopr"
NEW="$HOME/.config/al1"
if [[ -d "$OLD" && ! -e "$NEW" ]]; then
  mv "$OLD" "$NEW"
  for f in "$NEW"/wopr.db*; do [[ -e "$f" ]] && mv "$f" "$NEW/al1.db${f##*/wopr.db}"; done
  for f in "$NEW"/backups/wopr-*.db; do [[ -e "$f" ]] && mv "$f" "$NEW/backups/al1-${f##*/wopr-}"; done
  echo "==> Moved $OLD to $NEW"

  # Settings move with the data, once. A deleted domain can still read as empty, and importing
  # that would wipe AL 1's settings.
  if defaults export local.wopr - >/dev/null 2>&1; then
    defaults export local.wopr - | defaults import local.al1 -
    defaults delete local.wopr || true
    echo "==> Moved app settings to local.al1"
  fi
fi
rm -f "$HOME/.local/bin/wopr"
rm -rf "/Applications/WOPR.app"
if security find-generic-password -s wopr-capture >/dev/null 2>&1 && ! security find-generic-password -s al1-capture >/dev/null 2>&1; then
  echo "==> Phone capture needs its password under the new Keychain name:"
  echo "    security add-generic-password -s al1-capture -a USER -w"
fi

BIN_DIR="$HOME/.local/bin"
mkdir -p "$BIN_DIR"
install -m 755 target/release/al1 "$BIN_DIR/al1"
echo "==> Installed $BIN_DIR/al1"

rm -rf "/Applications/AL 1.app"
cp -R "$APP" /Applications/
echo "==> Installed /Applications/AL 1.app"
