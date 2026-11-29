<p align="center">
  <img src="assets/banner.png" alt="MicFlow — Wireless mic button to macOS shortcut" width="760">
</p>

<p align="center">
  <a href="README.md">简体中文</a> · <strong>English</strong>
</p>

<p align="center">
  Turn the physical link button on your <strong>DJI Mic Mini</strong> transmitter into any global macOS shortcut.<br>
  No Karabiner · No kernel extensions · Native menu bar app · Supports both <strong>USB Receiver</strong> and <strong>Direct Bluetooth</strong>.
</p>

---

## Features

- **Auto-Switching Dual Transport**: Defaults to **Auto (USB First)** — uses the DJI USB receiver when plugged in and seamlessly falls back to a paired Bluetooth transmitter.
- **Flexible Shortcut Recording**: Record single keys, modifier chords (e.g. `⌘ + ⇧ + Space`), or **standalone modifier keys** (e.g. Right Option, Fn) — ideal for Wispr Flow, Typeless, Raycast, and dictation apps.
- **100% Native & Zero Dependencies**: Written in Swift / SwiftUI using native `IOKit`, `IOBluetooth`, `CoreAudio`, and `ServiceManagement`. No Karabiner-Elements or DriverKit approval required.
- **Thoughtful Menu Bar Experience**: Opens the main window on launch for quick setup, stays in the menu bar when closed; optional **Launch at Login**, **Start Silently**, **USB Plug-In Auto-Launch** (zero-resident `launchd` XPC trigger), **menu bar pulse feedback**, and live **English / Chinese** switching.

## USB Receiver vs. Direct Bluetooth

| Capability | USB Receiver (Recommended) | Direct Bluetooth |
| --- | --- | --- |
| **Link Button Short-Press** | ✅ Reliable (USB HID Consumer Control) | ✅ Reliable (Native `IOBluetooth` RFCOMM CH 12) |
| **Tested Firmware** | `01.01.00.56` / `02.03.17.00` | `01.01.00.56` / `02.03.17.00` |
| **Mid-Recording Stop Press** | ✅ Full support (48kHz USB Audio + HID) | ✅ Full support via built-in **MicFlow DJI Mic** (48kHz virtual mic decoded directly from RFCOMM CH 12 LC3 stream — bypasses Bluetooth HFP SCO conflict and upgrades 16kHz HFP to 48kHz) |
| **macOS Permissions** | Accessibility + Input Monitoring | Accessibility + Bluetooth |

## Installation

1. Download the latest `MicFlow-x.y.z-macOS-arm64.dmg` from [Releases](../../releases) and drag `MicFlow.app` to **Applications**.
2. **First Launch (ad-hoc signed build)**: If macOS warns about an unverified developer, clear the quarantine attribute once:
   ```bash
   xattr -cr /Applications/MicFlow.app
   ```
3. **Grant Permissions**:
   - **Accessibility** (required to post keyboard shortcuts);
   - **Input Monitoring** (only required for USB Receiver mode);
   - **Bluetooth** (prompted automatically when using Bluetooth mode).
   > If macOS caches the permission state after enabling it in System Settings, click **Relaunch App** inside MicFlow.

## Build & Release from Source

Requires macOS 14+, Apple Command Line Tools, and `liblc3` (installed via Homebrew):

```bash
# Install liblc3 dependency (bundled automatically inside MicFlow.app)
brew install liblc3

# Build local build/MicFlow.app (including MicFlowAudio.driver)
bash build.sh

# Run unit tests + build DMG, ZIP, and SHA256SUMS.txt
bash release.sh
```

## Protocol Credits

- [saqibnizami/dji-mic-for-wispr-flow](https://github.com/saqibnizami/dji-mic-for-wispr-flow/blob/main/docs/research.md)
- [jtc268/dji-mic-mini-action-button](https://github.com/jtc268/dji-mic-mini-action-button)
- [ShadowBitBasher/DJI-Mic-Control](https://github.com/ShadowBitBasher/DJI-Mic-Control/blob/main/PROTOCOL.md)
- [google/liblc3](https://github.com/google/liblc3) — 48 kHz LC3plus decoding for Bluetooth RFCOMM CH 12 (Apache-2.0)

## License

[MIT License](LICENSE)
