#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
rm -rf "build/DJI Mic Mini Shortcuts.app"

ARCH="$(uname -m)"
app="build/MicFlow.app"
driver="build/MicFlowAudio.driver"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks" build/module-cache
cp Info.plist "$app/Contents/Info.plist"
if [ -f "assets/AppIcon.icns" ]; then
  cp "assets/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
fi

# 1. Build CoreAudio HAL virtual microphone driver (MicFlowAudio.driver)
rm -rf "$driver" "$app/Contents/Resources/MicFlowAudio.driver"
mkdir -p "$driver/Contents/MacOS"
cp driver/Info.plist "$driver/Contents/Info.plist"
clang -bundle -O2 -Wall -Wextra -Werror \
  -target "${ARCH}-apple-macosx14.0" \
  -framework CoreFoundation \
  -framework CoreAudio \
  driver/MicFlowAudio.c \
  -o "$driver/Contents/MacOS/MicFlowAudio"
codesign --force --sign - "$driver"
cp -R "$driver" "$app/Contents/Resources/MicFlowAudio.driver"

# 2. Locate liblc3 (Google Apache-2.0 LC3/LC3plus codec) and bundle inside app
LIBLC3_PREFIX=""
if command -v brew >/dev/null 2>&1 && brew --prefix liblc3 >/dev/null 2>&1; then
  LIBLC3_PREFIX="$(brew --prefix liblc3)"
elif [ -d "/opt/homebrew/opt/liblc3" ]; then
  LIBLC3_PREFIX="/opt/homebrew/opt/liblc3"
elif [ -d "/usr/local/opt/liblc3" ]; then
  LIBLC3_PREFIX="/usr/local/opt/liblc3"
fi
if [ -z "$LIBLC3_PREFIX" ] || [ ! -f "$LIBLC3_PREFIX/include/lc3.h" ]; then
  echo "error: liblc3 not found. Install with: brew install liblc3" >&2
  exit 1
fi

LIBLC3_DYLIB="$(realpath "$LIBLC3_PREFIX/lib/liblc3.1.dylib")"
cp -f "$LIBLC3_DYLIB" "$app/Contents/Frameworks/liblc3.1.dylib"
chmod 755 "$app/Contents/Frameworks/liblc3.1.dylib"
install_name_tool -id "@executable_path/../Frameworks/liblc3.1.dylib" "$app/Contents/Frameworks/liblc3.1.dylib"

# Compile C LC3 shim object
clang -c -O2 -Wall -Wextra -Werror \
  -target "${ARCH}-apple-macosx14.0" \
  -I"$LIBLC3_PREFIX/include" \
  LC3Shim.c \
  -o build/LC3Shim.o

# 3. Work around macOS CLT upgrade leftover where both module.modulemap and bridging.modulemap define SwiftBridging.
EXTRA_SWIFT_FLAGS=()
if [ -f "/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap" ] && \
   [ -f "/Library/Developer/CommandLineTools/usr/include/swift/bridging.modulemap" ]; then
  mkdir -p build/vfs
  : > build/vfs/empty.modulemap
  cat > build/vfs/overlay.yaml <<EOF
{
  "version": 0,
  "roots": [
    {
      "name": "/Library/Developer/CommandLineTools/usr/include/swift",
      "type": "directory",
      "contents": [
        {
          "name": "module.modulemap",
          "type": "file",
          "external-contents": "$PWD/build/vfs/empty.modulemap"
        }
      ]
    }
  ]
}
EOF
  EXTRA_SWIFT_FLAGS+=(-vfsoverlay "$PWD/build/vfs/overlay.yaml" -Xcc -ivfsoverlay -Xcc "$PWD/build/vfs/overlay.yaml")
fi

# 4. Compile MicFlow app binary
swiftc -module-cache-path build/module-cache -O -parse-as-library \
  "${EXTRA_SWIFT_FLAGS[@]}" \
  -target "${ARCH}-apple-macosx14.0" \
  -import-objc-header LC3Shim.h \
  -framework IOBluetooth \
  -framework CoreBluetooth \
  -framework CoreAudio \
  -framework ServiceManagement \
  -L"$app/Contents/Frameworks" \
  -llc3.1 \
  build/LC3Shim.o \
  App.swift Localization.swift USBReceiver.swift BluetoothReceiver.swift BluetoothAudioBridge.swift BluetoothDiagnostics.swift PacketDecoder.swift LaunchSettings.swift \
  -o "$app/Contents/MacOS/MicFlow"

# Ensure embedded Framework load path & clean ad-hoc signing
OLD_LC3_PATH="$(otool -L "$app/Contents/MacOS/MicFlow" | awk '/liblc3/{print $1; exit}')"
if [ -n "$OLD_LC3_PATH" ] && [ "$OLD_LC3_PATH" != "@executable_path/../Frameworks/liblc3.1.dylib" ]; then
  install_name_tool -change "$OLD_LC3_PATH" "@executable_path/../Frameworks/liblc3.1.dylib" "$app/Contents/MacOS/MicFlow"
fi

xattr -cr "$app"
codesign --force --sign - "$app/Contents/Frameworks/liblc3.1.dylib"
codesign --force --sign - "$app/Contents/Resources/MicFlowAudio.driver"
codesign --force --sign - "$app"
printf '%s\n' "$PWD/$app"
