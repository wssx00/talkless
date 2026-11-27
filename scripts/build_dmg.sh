#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/build/Talkless.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/Resources/Info.plist")"
DMG_NAME="Talkless-${VERSION}.dmg"
DMG_PATH="$ROOT_DIR/build/$DMG_NAME"
STAGING_DIR="$ROOT_DIR/build/dmg-staging"

if [ ! -d "$APP_BUNDLE" ]; then
    echo "Error: primero ejecuta ./scripts/build_app.sh"
    exit 1
fi

rm -rf "$STAGING_DIR" "$DMG_PATH"
mkdir -p "$STAGING_DIR"
cp -R "$APP_BUNDLE" "$STAGING_DIR/Talkless.app"
ln -s /Applications "$STAGING_DIR/Applications"

echo "Empaquetando $DMG_NAME..."
hdiutil create \
    -volname "Talkless" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

rm -rf "$STAGING_DIR"
echo "Instalador listo en: $DMG_PATH"
