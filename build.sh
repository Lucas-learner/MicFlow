#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
rm -rf "build/DJI Mic Mini Shortcuts.app"
app="build/MicFlow.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
if [ -f "assets/AppIcon.icns" ]; then
  cp "assets/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
fi
swiftc -module-cache-path build/module-cache -O -parse-as-library \
  -target "$(uname -m)-apple-macosx14.0" \
  -framework IOBluetooth \
  -framework ServiceManagement \
  App.swift Localization.swift USBReceiver.swift BluetoothReceiver.swift PacketDecoder.swift LaunchSettings.swift \
  -o "$app/Contents/MacOS/MicFlow"
xattr -cr "$app"
codesign --force --sign - "$app"
printf '%s\n' "$PWD/$app"
