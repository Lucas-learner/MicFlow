#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)
ARCH=$(uname -m)
APP="build/MicFlow.app"
OUT_DIR="build/release"
DMG="$OUT_DIR/MicFlow-${VERSION}-macOS-${ARCH}.dmg"
ZIP="$OUT_DIR/MicFlow-${VERSION}-macOS-${ARCH}.zip"

echo "==> Running unit tests..."
mkdir -p build "$OUT_DIR"
swiftc -parse-as-library tests/DecoderTest.swift PacketDecoder.swift -o build/DecoderTest
./build/DecoderTest
rm -f build/DecoderTest

echo "==> Building MicFlow.app (${VERSION}, ${ARCH})..."
bash build.sh

echo "==> Packaging DMG..."
STAGING=$(mktemp -d)
trap 'rm -rf "$STAGING"' EXIT
cp -R "$APP" "$STAGING/MicFlow.app"
ln -s /Applications "$STAGING/Applications"
rm -f "$DMG" "$ZIP"
hdiutil create -volname "MicFlow" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null

echo "==> Packaging ZIP..."
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

echo "==> Generating SHA256SUMS.txt..."
(
  cd "$OUT_DIR"
  shasum -a 256 "$(basename "$DMG")" "$(basename "$ZIP")" > SHA256SUMS.txt
)

echo "==> Release artifacts ready:"
ls -lh "$OUT_DIR"
cat "$OUT_DIR/SHA256SUMS.txt"
