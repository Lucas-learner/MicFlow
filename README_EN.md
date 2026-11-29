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
| **Mid-Recording Stop Press** | ✅ Full support (48kHz USB Audio + HID) | ✅ With the included **MicFlow DJI Mic** microphone |
| **macOS Permissions** | Accessibility + Input Monitoring | Accessibility + Bluetooth |

## Installation

Requires macOS 14 or later. Audio components are included; no Homebrew or development tools are needed.

1. Download the package for your Mac from [Releases](../../releases), drag MicFlow to Applications, and open it.
2. Follow the app to allow Accessibility. USB also needs Input Monitoring; Bluetooth needs Bluetooth permission and a paired transmitter.
3. For Bluetooth, click **Install Microphone** beside the connection status and approve the system installation prompt. Audio will briefly stop. Select **MicFlow DJI Mic** in your dictation app, the connection row will show **Normal** when audio is streaming.

For the **USB receiver**, select its native input (it may appear as **Wireless Mic Rx**) in your dictation app, or use the system default after it switches to the receiver. **MicFlow DJI Mic is only for direct Bluetooth** and receives no audio in USB mode. When switching to USB, MicFlow replaces its own virtual input as the system default with the DJI USB receiver. Inputs pinned separately inside dictation apps must be changed in those apps.
4. Record the shortcut used by your dictation app and test it. Press the transmitter's link button to start and stop dictation.

Close the window to leave MicFlow in the menu bar. If permissions have not refreshed, click **Relaunch App**.

### If macOS blocks the first launch

Current unnotarized builds, including test builds, may require an extra step:

- **Unidentified developer / Apple cannot check for malicious software**: try opening the app once, then go to **System Settings → Privacy & Security → Open Anyway** beside the MicFlow notice and confirm. See [Apple’s instructions](https://support.apple.com/en-us/102445).
- **App is damaged and cannot be opened**: download it again from this project’s Releases and verify the published SHA256 checksum. If the download is intact and trusted but the warning persists, run:

  ```bash
  xattr -cr /Applications/MicFlow.app
  ```

  This clears extended attributes, including download quarantine, only on the specified app. It does not repair corrupted files. For a separate test build, use its actual path and quote paths containing spaces.

Public releases require signing and notarization; local test packages may still show these warnings.


## Build & Release from Source

Requires macOS 14+ and Xcode Command Line Tools. Pinned codec sources are included; Homebrew is not required.

```bash
bash build.sh
bash tests/run.sh
```

Public releases require a Developer ID Application identity and an existing notarytool keychain profile:

```bash
SIGN_IDENTITY="Developer ID Application: …" NOTARY_PROFILE="…" bash release.sh
```

The release script validates dependencies, signs, notarizes, and staples artifacts. `ALLOW_UNSIGNED_RELEASE=1 bash release.sh` is available only for local packaging checks; those artifacts must not be published. See [DEVELOPMENT.md](DEVELOPMENT.md).

## Protocol Credits

Thanks to [@theonlin0725](https://github.com/theonlin0725) for the Bluetooth audio and virtual microphone implementation in [PR #1](https://github.com/Lucas-learner/MicFlow/pull/1).

- [saqibnizami/dji-mic-for-wispr-flow](https://github.com/saqibnizami/dji-mic-for-wispr-flow/blob/main/docs/research.md)
- [jtc268/dji-mic-mini-action-button](https://github.com/jtc268/dji-mic-mini-action-button)
- [ShadowBitBasher/DJI-Mic-Control](https://github.com/ShadowBitBasher/DJI-Mic-Control/blob/main/PROTOCOL.md)
- [google/liblc3](https://github.com/google/liblc3) — 48 kHz LC3plus decoding for Bluetooth RFCOMM CH 12 (Apache-2.0)

## License

[MIT License](LICENSE). Bundled liblc3 is licensed under [Apache-2.0](vendor/liblc3/LICENSE).
