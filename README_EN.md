<p align="center">
  <img src="assets/github-banner.png" alt="MicFlow — Press your DJI Mic Mini. Start dictating on macOS." width="1200">
</p>

<p align="center">
  <a href="https://github.com/Lucas-learner/MicFlow/releases/latest"><img src="https://img.shields.io/github/v/release/Lucas-learner/MicFlow?label=Release&color=10C86B&labelColor=131519" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-131519?style=flat&logo=apple&logoColor=white" alt="macOS 14+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-131519?style=flat" alt="MIT License"></a>
</p>

<p align="center">
  <a href="README.md">简体中文</a> · <strong>English</strong> · <a href="https://micflow.zhang.sarl">Website</a> · <a href="https://github.com/Lucas-learner/MicFlow/releases/latest">Download Latest</a>
</p>

<p align="center">
  Turn the physical link button on your <strong>DJI Mic Mini</strong> transmitter into any global macOS shortcut.<br>
  USB receiver and direct Bluetooth support. Free, open source, and entirely local.
</p>

---

## Features

- **USB & Bluetooth, auto-switched**: Uses the DJI USB receiver whenever plugged in and seamlessly falls back to a paired Bluetooth transmitter. Start and stop dictation with the same link button in either mode.
- **Record any shortcut**: Map single keys, combos such as `⌘ + ⇧ + Space`, or standalone modifiers like Right Option and Fn.
- **Lightweight, native, and out of your way**: No Karabiner-Elements, DriverKit system extensions, or third-party runtimes. Lives quietly in the menu bar with Launch at Login, silent startup, USB plug-in auto-launch, and English / Chinese switching.

Works with **Wispr Flow · Typeless · Raycast · macOS Dictation · Any shortcut-driven app**.

## Two Ways to Connect

| Capability | USB Receiver (Recommended) | Direct Bluetooth |
| --- | --- | --- |
| **Link button trigger** | Fast, rock-solid plug-and-play | Connects directly to your paired transmitter |
| **Mid-recording stop press** | Full support with native receiver audio | Supported via the built-in `MicFlow DJI Mic` |
| **Input in your dictation app** | Native receiver input, often `Wireless Mic Rx` | `MicFlow DJI Mic` |
| **Required permissions** | Accessibility + Input Monitoring | Accessibility + Bluetooth |
| **Best for** | Everyday desk setups with zero fuss | Working on the go without carrying a receiver |

Verified on DJI Mic Mini firmware `01.01.00.56` and `02.03.17.00`.

## Up and Running in a Minute

Requires **macOS 14 (Sonoma) or later**. All audio components are included; no Homebrew or development tools are needed.

1. **Download & Install**: Open [Releases](https://github.com/Lucas-learner/MicFlow/releases/latest), choose `arm64` for Apple Silicon or `x86_64` for Intel. Open the `.dmg`, drag `MicFlow.app` into Applications, and launch it.
2. **Grant Permissions**: Allow Accessibility so MicFlow can send shortcuts. USB also requires Input Monitoring; direct Bluetooth requires Bluetooth access and a transmitter paired in macOS Bluetooth settings.
3. **Choose the Right Microphone**:
   - **USB receiver**: Select its native input (often `Wireless Mic Rx`) in your dictation app. `MicFlow DJI Mic` does not receive audio in USB mode.
   - **Direct Bluetooth**: Click **Install Microphone** beside the connection status and approve the system prompt once. Audio will briefly stop during installation. Then select `MicFlow DJI Mic` in your dictation app. The connection row shows **Normal** when audio is streaming.
4. **Record & Speak**: Record the shortcut used by your dictation app and test it. Short-press the transmitter's link button to start and stop dictation.

Close the window to leave MicFlow in the menu bar. If updated permissions have not taken effect, click **Relaunch App**.

<details>
<summary><strong>Blocked by macOS on first launch?</strong></summary>

Unnotarized builds, including test builds, may require an extra step:

- **Unidentified developer / Apple cannot check for malicious software**: Try opening the app once, then go to **System Settings → Privacy & Security → Open Anyway** beside the MicFlow notice. See [Apple’s instructions](https://support.apple.com/en-us/102445).
- **App is damaged and cannot be opened**: Download it again from this project’s Releases and verify the published SHA256 checksum. If the download is intact and trusted, run:

  ```bash
  xattr -cr /Applications/MicFlow.app
  ```

  This clears extended attributes, including download quarantine, only on the specified app. It does not repair corrupted files. For a separate test build, use its actual path and quote paths containing spaces.

Public releases require signing and notarization; local test packages may still show these warnings.

</details>

## Why the Link Button Instead of Power?

Hardware testing on firmware `01.01.00.56` and `02.03.17.00` found that short-pressing the power button does not report an event to macOS, so MicFlow currently maps the link button only. See [DEVELOPMENT.md](DEVELOPMENT.md) for the complete Bluetooth, USB HID, and audio research notes.

## Build from Source

Requires macOS 14+ and Xcode Command Line Tools. Pinned LC3 sources are included; Homebrew is not required.

```bash
bash build.sh       # Local build with ad-hoc signing
bash tests/run.sh   # Decoder and audio codec tests
```

Public releases require a Developer ID Application identity and an existing notarytool keychain profile:

```bash
SIGN_IDENTITY="Developer ID Application: …" NOTARY_PROFILE="…" bash release.sh
```

The release script validates dependencies, signs, notarizes, and staples artifacts. `ALLOW_UNSIGNED_RELEASE=1 bash release.sh` is available only for local packaging checks; those artifacts must not be published. See [DEVELOPMENT.md](DEVELOPMENT.md).

## Credits & References

Thanks to [@theonlin0725](https://github.com/theonlin0725) for the Bluetooth audio and virtual microphone implementation in [PR #1](https://github.com/Lucas-learner/MicFlow/pull/1).

- [saqibnizami/dji-mic-for-wispr-flow](https://github.com/saqibnizami/dji-mic-for-wispr-flow/blob/main/docs/research.md) — USB receiver HID research
- [jtc268/dji-mic-mini-action-button](https://github.com/jtc268/dji-mic-mini-action-button) — Bluetooth SPP status-frame parsing
- [ShadowBitBasher/DJI-Mic-Control](https://github.com/ShadowBitBasher/DJI-Mic-Control/blob/main/PROTOCOL.md) — USB DUML protocol documentation
- [google/liblc3](https://github.com/google/liblc3) — 48 kHz LC3plus real-time audio decoding (Apache-2.0)

## License

[MIT License](LICENSE). Bundled liblc3 is licensed under [Apache-2.0](vendor/liblc3/LICENSE).

<p align="center">
  <sub><a href="https://micflow.zhang.sarl">Website</a> · <a href="https://github.com/Lucas-learner/MicFlow/releases">Releases</a> · <a href="CHANGELOG.md">Changelog</a> · Feedback welcome on GitHub</sub>
</p>
