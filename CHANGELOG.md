# Changelog

## v0.6.1 (2026-11-29)

- Keep USB audio on the DJI receiver's native input (such as Wireless Mic Rx); stop virtual audio in USB mode and restore the receiver when the system default is still MicFlow DJI Mic.
- Limit Bluetooth HFP output protection to Bluetooth mode and Bluetooth devices.
- Show the main window after permission setup and explicit relaunch, including when silent startup is enabled.
- Clarify USB and Bluetooth input selection in both READMEs.

## v0.6.0 (2026-11-29)

- Add the built-in MicFlow DJI Mic input for pure Bluetooth dictation with start/stop from the transmitter link button.
- Simplify connection status and microphone setup into one row; show install or repair actions only when needed.
- Bundle the pinned LC3 codec for macOS 14+, with no Homebrew runtime dependency.
- Improve component setup, version checks, and connection status updates.
- Clarify first-launch security prompts in Chinese and English documentation.
- Thanks to [@theonlin0725](https://github.com/theonlin0725) for the Bluetooth audio implementation in [PR #1](https://github.com/Lucas-learner/MicFlow/pull/1).

## v0.5.0 (2026-11-28)

### Highlights
- **Rebranded to MicFlow** with a new minimalist `·///` brand identity, macOS App Icon (`AppIcon.icns`), and custom menu bar template icon.
- **Native macOS Bluetooth Direct Connection** via `IOBluetooth` RFCOMM SPP (Channel 12) — works without any kernel extensions or Karabiner-Elements, verified on DJI Mic Mini firmware `01.01.00.56` and `02.03.17.00`.
- **Smart Auto Mode (USB First)**: Automatically listens to the DJI USB receiver when plugged in, or falls back to a paired Bluetooth DJI Mic Mini transmitter.
- **Menu Bar App + Startup Controls**:
  - Runs cleanly in the macOS menu bar (`LSUIElement`), opens main window on manual launch, with optional silent menu-bar startup.
  - Optional **Launch at Login** (`SMAppService.mainApp`) and zero-overhead **USB Auto-Launch** (`launchd` IOKit XPC event consumer).
  - Real-time **Chinese / English / System** language switching in Settings.
- **Bluetooth HFP SCO Awareness**: Automatically pauses RFCOMM watchdog while the Bluetooth mic is actively recording via HFP SCO, and cleanly reconnects once recording finishes.
- **Non-blocking Permission Flow**: Allows skipping initial setup with an inline main-window reminder banner and 1-click **Relaunch App** for macOS TCC refresh.
