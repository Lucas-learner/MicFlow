<p align="center">
  <img src="assets/banner.png" alt="MicFlow — Wireless mic button to macOS shortcut" width="760">
</p>

<p align="center">
  <strong>简体中文</strong> · <a href="README_EN.md">English</a>
</p>

<p align="center">
  把 <strong>DJI Mic Mini</strong> 发射器上的物理配对键变成任意 macOS 全局快捷键。<br>
  免 Karabiner · 免内核扩展 · 原生菜单栏常驻 · 同时支持 <strong>USB 接收器</strong> 与 <strong>蓝牙直连</strong>。
</p>

---

## 核心特性

- **双连接模式 + 自动切换**：默认「自动（优先 USB）」，插上 USB 接收器走 USB，拔掉后自动无缝切到蓝牙直连。
- **任意快捷键录制**：支持单键、组合键（如 `⌘ + ⇧ + Space`）以及**单独修饰键**（如右 Option、Fn），完美适配 Wispr Flow、Typeless、Raycast 等语音输入与效率工具。
- **纯原生零依赖**：基于 Swift / SwiftUI / IOKit / IOBluetooth 构建，无需安装 Karabiner-Elements 或审批 DriverKit 系统扩展。
- **轻巧菜单栏常驻**：打开自动弹出主窗口方便配置，关闭后常驻顶部菜单栏；可选**开机自启**、**静默驻留**、**插入 USB 接收器自动启动**、**触发图标闪烁反馈**，并支持中英文实时切换。

## USB 接收器 vs 蓝牙直连

| 对比项 | USB 接收器（推荐） | 蓝牙直连 |
| --- | --- | --- |
| **短按配对键触发** | ✅ 稳定（HID 消费控制） | ✅ 稳定（原生 `IOBluetooth` RFCOMM CH 12） |
| **已验证固件** | `01.01.00.56` / `02.03.17.00` | `01.01.00.56` / `02.03.17.00` |
| **边用 Mic Mini 录音边再次短按结束** | ✅ 完全支持（48kHz USB 音频互不冲突） | ✅ 完全支持（安装内置 `MicFlow DJI Mic` 48kHz 虚拟麦克风，直接解码蓝牙 CH 12 LC3 音频流，绕开 HFP SCO 冲突且音质从 16kHz 提升至 48kHz） |
| **所需 macOS 权限** | 辅助功能 + 输入监控 | 辅助功能 + 蓝牙 |

## 安装与首次使用

1. 前往 [Releases](../../releases) 下载最新 `MicFlow-x.y.z-macOS-arm64.dmg`，将 `MicFlow.app` 拖入「应用程序」。
2. **首次打开（未公证独立分发版）**：如 macOS 提示无法验证开发者，在终端执行一次：
   ```bash
   xattr -cr /Applications/MicFlow.app
   ```
   再双击打开即可。
3. **授权权限**：
   - **发送快捷键（辅助功能 / 设备控制与数据访问）**：两种连接方式均需要；
   - **输入监控**：使用 USB 接收器时需要；
   - **蓝牙权限**：使用蓝牙直连时在系统弹窗点允许。
   > 如已在系统设置中勾选但状态未即时刷新，点击应用内的「重新打开应用」即可生效。
4. 点击「录制快捷键」录下目标按键，点「测试当前快捷键」验证，完成后关闭窗口即可常驻菜单栏使用。

## 关于短按电源键

在 `01.01.00.56` 与 `02.03.17.00` 固件的实机抓包测试中（覆盖蓝牙 CH 12、USB Interface 0 全 HID 报告与 USB Interface 6 DUML 心跳），当前硬件组合下短按发射器电源键未向主机上报按键事件，因此现版本仅映射配对键。详见 [DEVELOPMENT.md](DEVELOPMENT.md)。

## 从源码构建与打包

需要 macOS 14+、Xcode Command Line Tools 与 `liblc3`（通过 Homebrew 安装）：

```bash
# 安装 LC3 解码库依赖（构建时会自动打包进 MicFlow.app）
brew install liblc3

# 仅本地构建 build/MicFlow.app（含 MicFlowAudio.driver）
bash build.sh

# 运行单测 + 构建并生成 DMG / ZIP / SHA256SUMS.txt
bash release.sh
```

## 致谢与协议参考

- [saqibnizami/dji-mic-for-wispr-flow](https://github.com/saqibnizami/dji-mic-for-wispr-flow/blob/main/docs/research.md) — USB 接收器 HID 调研
- [jtc268/dji-mic-mini-action-button](https://github.com/jtc268/dji-mic-mini-action-button) — 蓝牙 SPP `55 16` 状态帧解析参考
- [ShadowBitBasher/DJI-Mic-Control](https://github.com/ShadowBitBasher/DJI-Mic-Control/blob/main/PROTOCOL.md) — USB Interface 6 DUML 协议文档
- [google/liblc3](https://github.com/google/liblc3) — 蓝牙 CH 12 48kHz LC3plus 实时音频解码（Apache-2.0）

## 开源协议

[MIT License](LICENSE)
