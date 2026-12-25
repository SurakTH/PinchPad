#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

if [[ ! -d "dist/LaunchGrid.app" ]]; then
    ./scripts/build-app.sh
fi

ARCH="$(uname -m)"
DMG_PATH="dist/LaunchGrid-1.0.0-${ARCH}.dmg"
STAGE_DIR="dist/dmg-stage"

rm -rf "$STAGE_DIR" "$DMG_PATH"
mkdir -p "$STAGE_DIR"

cp -R "dist/LaunchGrid.app" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"

echo "Creating $DMG_PATH..."
hdiutil create \
    -volname "LaunchGrid" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

rm -rf "$STAGE_DIR"
echo "Created $DMG_PATH"
