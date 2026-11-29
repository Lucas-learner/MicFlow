#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)
ARCH=${ARCH:-$(uname -m)}
export ARCH
# Signing and notarization are the default. Unnotarized distribution is an
# explicit publisher choice; disclose it and first-launch steps in the release.
if [ "${ALLOW_UNSIGNED_RELEASE:-0}" != "1" ]; then
  : "${SIGN_IDENTITY:?Set SIGN_IDENTITY to a Developer ID Application identity}"
  : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to an existing notarytool keychain profile}"
  if [ "$SIGN_IDENTITY" = "-" ]; then
    echo "Public releases require Developer ID signing." >&2
    exit 1
  fi
  export SIGN_IDENTITY
fi
APP="build/MicFlow.app"
OUT_DIR="build/release"
DMG="$OUT_DIR/MicFlow-${VERSION}-macOS-${ARCH}.dmg"
ZIP="$OUT_DIR/MicFlow-${VERSION}-macOS-${ARCH}.zip"

echo "==> Running unit tests..."
mkdir -p build "$OUT_DIR"
bash tests/run.sh

echo "==> Building MicFlow.app (${VERSION}, ${ARCH})..."
bash build.sh

echo "==> Checking bundled codec deployment target..."
vtool -show-build "$APP/Contents/Frameworks/liblc3.1.dylib" | awk '
  $1 == "minos" { found=1; if ($2 != "14.0") exit 1 }
  END { if (!found) exit 1 }'
if otool -L "$APP/Contents/MacOS/MicFlow" "$APP/Contents/Frameworks/liblc3.1.dylib" | /usr/bin/grep -E '/(opt/homebrew|usr/local)/'; then
  echo "Unexpected external runtime dependency" >&2
  exit 1
fi
if [ "${ALLOW_UNSIGNED_RELEASE:-0}" != "1" ]; then
  echo "==> Notarizing application..."
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT_DIR/notarize.zip"
  xcrun notarytool submit "$OUT_DIR/notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  rm "$OUT_DIR/notarize.zip"
  xcrun stapler staple "$APP"
  spctl --assess --type execute "$APP"
fi

echo "==> Packaging DMG..."
STAGING=$(mktemp -d)
trap 'rm -rf "$STAGING"' EXIT
cp -R "$APP" "$STAGING/MicFlow.app"
ln -s /Applications "$STAGING/Applications"
rm -f "$DMG" "$ZIP"
hdiutil create -volname "MicFlow" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null

if [ "${ALLOW_UNSIGNED_RELEASE:-0}" != "1" ]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
fi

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
