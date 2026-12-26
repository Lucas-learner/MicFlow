#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
rm -rf "build/DJI Mic Mini Shortcuts.app"

ARCH="${ARCH:-$(uname -m)}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
sign_bundle() {
  if [ "$SIGN_IDENTITY" = "-" ]; then
    codesign --force --sign - "$1"
  else
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$1"
  fi
}
app="build/MicFlow.app"
executable="MicFlow"
if [ "${TEST_BUILD:-0}" = "1" ]; then
  app="build/MicFlow Test.app"
  executable="MicFlowTest"
fi
driver="build/MicFlowAudio.driver"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks" build/module-cache
cp Info.plist "$app/Contents/Info.plist"
if [ "${TEST_BUILD:-0}" = "1" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier local.lucas.micflow.preview" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleName MicFlow Test" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName MicFlow Test" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $executable" "$app/Contents/Info.plist"
fi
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
sign_bundle "$driver"
cp -R "$driver" "$app/Contents/Resources/MicFlowAudio.driver"

# Build the pinned codec for the same OS/architecture as the app. No Homebrew runtime.
clang -dynamiclib -O2 -fvisibility=hidden \
  -target "${ARCH}-apple-macosx14.0" \
  -Ivendor/liblc3/include -Ivendor/liblc3/src \
  vendor/liblc3/src/{attdet,bits,bwdet,energy,lc3,ltpf,mdct,plc,sns,spec,tables,tns}.c \
  -install_name "@executable_path/../Frameworks/liblc3.1.dylib" \
  -o "$app/Contents/Frameworks/liblc3.1.dylib"
cp vendor/liblc3/LICENSE "$app/Contents/Resources/liblc3-LICENSE.txt"
clang -c -O2 -Wall -Wextra -Werror \
  -target "${ARCH}-apple-macosx14.0" -Ivendor/liblc3/include \
  LC3Shim.c -o build/LC3Shim.o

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
  ${EXTRA_SWIFT_FLAGS[@]+"${EXTRA_SWIFT_FLAGS[@]}"} \
  -target "${ARCH}-apple-macosx14.0" \
  -import-objc-header LC3Shim.h \
  -framework IOBluetooth \
   -framework CoreAudio \
  -framework ServiceManagement \
  -L"$app/Contents/Frameworks" \
  -llc3.1 \
  build/LC3Shim.o \
  App.swift Localization.swift USBReceiver.swift BluetoothReceiver.swift BluetoothAudioBridge.swift PacketDecoder.swift LaunchSettings.swift AccessibilityFocus.swift \
  -o "$app/Contents/MacOS/$executable"

# Ensure embedded Framework load path & clean ad-hoc signing
OLD_LC3_PATH="$(otool -L "$app/Contents/MacOS/$executable" | awk '/liblc3/{print $1; exit}')"
if [ -n "$OLD_LC3_PATH" ] && [ "$OLD_LC3_PATH" != "@executable_path/../Frameworks/liblc3.1.dylib" ]; then
  install_name_tool -change "$OLD_LC3_PATH" "@executable_path/../Frameworks/liblc3.1.dylib" "$app/Contents/MacOS/$executable"
fi

xattr -cr "$app"
sign_bundle "$app/Contents/Frameworks/liblc3.1.dylib"
sign_bundle "$app/Contents/Resources/MicFlowAudio.driver"
sign_bundle "$app"
codesign --verify --deep --strict "$app"
printf '%s\n' "$PWD/$app"
