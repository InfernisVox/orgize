#!/bin/zsh
# Builds Orgize.app (with the embedded widget extension) using only the Xcode Command Line Tools.
#
#   scripts/build.sh            build into ./build/Orgize.app
#   scripts/build.sh --install  also copy to /Applications (or ~/Applications) and launch
set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"
VERSION="0.1.0"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
CONFIG="release"
OUT="$ROOT/build"
APP="$OUT/Orgize.app"
SIGN_ID="${ORGIZE_SIGN_IDENTITY:--}"   # "-" = ad-hoc; set to a Developer ID to sign properly

echo "› Compiling ($CONFIG)…"
swift build --build-system native -c "$CONFIG" --product Orgize
swift build --build-system native -c "$CONFIG" --product OrgizeWidget
BIN="$(swift build --build-system native -c "$CONFIG" --show-bin-path)"

echo "› Assembling bundle…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/PlugIns"
APPEX="$APP/Contents/PlugIns/OrgizeWidget.appex"
mkdir -p "$APPEX/Contents/MacOS"

cp "$BIN/Orgize" "$APP/Contents/MacOS/Orgize"
cp "$BIN/OrgizeWidget" "$APPEX/Contents/MacOS/OrgizeWidget"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Packaging/Info.plist > "$APP/Contents/Info.plist"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Packaging/Widget-Info.plist > "$APPEX/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [[ ! -f "$OUT/AppIcon.icns" ]]; then
  echo "› Rendering app icon…"
  swift "$ROOT/scripts/make-icon.swift" "$OUT/AppIcon.iconset" >/dev/null
  iconutil -c icns "$OUT/AppIcon.iconset" -o "$OUT/AppIcon.icns"
fi
cp "$OUT/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

echo "› Signing ($SIGN_ID)…"
codesign --force --sign "$SIGN_ID" --entitlements Packaging/Widget.entitlements --timestamp=none "$APPEX"
codesign --force --sign "$SIGN_ID" --entitlements Packaging/App.entitlements --timestamp=none "$APP"
codesign --verify --deep --strict "$APP"

echo "✓ Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  DEST="/Applications"
  [[ -w "$DEST" ]] || DEST="$HOME/Applications"
  mkdir -p "$DEST"
  osascript -e 'tell application id "de.orgize.app" to quit' >/dev/null 2>&1 || true
  sleep 1
  rm -rf "$DEST/Orgize.app"
  cp -R "$APP" "$DEST/"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST/Orgize.app" || true
  pluginkit -a "$DEST/Orgize.app/Contents/PlugIns/OrgizeWidget.appex" || true
  open "$DEST/Orgize.app"
  echo "✓ Installed to $DEST/Orgize.app"
fi
