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
- **开箱即用**：基于 Swift / SwiftUI / IOKit / IOBluetooth 构建，无需安装 Karabiner-Elements 或审批 DriverKit 系统扩展。
- **轻巧菜单栏常驻**：打开自动弹出主窗口方便配置，关闭后常驻顶部菜单栏；可选**开机自启**、**静默驻留**、**插入 USB 接收器自动启动**、**触发图标闪烁反馈**，并支持中英文实时切换。

## USB 接收器 vs 蓝牙直连

| 对比项 | USB 接收器（推荐） | 蓝牙直连 |
| --- | --- | --- |
| **短按配对键触发** | ✅ 稳定（HID 消费控制） | ✅ 稳定（原生 `IOBluetooth` RFCOMM CH 12） |
| **已验证固件** | `01.01.00.56` / `02.03.17.00` | `01.01.00.56` / `02.03.17.00` |
| **边用 Mic Mini 录音边再次短按结束** | ✅ 完全支持（48kHz USB 音频互不冲突） | ✅ 使用应用内置的「MicFlow DJI Mic」麦克风 |
| **所需 macOS 权限** | 辅助功能 + 输入监控 | 辅助功能 + 蓝牙 |

## 安装与首次使用

需要 macOS 14 或更新版本。应用已包含音频组件，无需安装 Homebrew 或其他运行环境。

1. 前往 [Releases](../../releases) 下载适合 Mac 芯片的安装包，将 `MicFlow.app` 拖入「应用程序」后打开。
2. 按应用提示授权「发送快捷键」。使用 USB 接收器时还需授权「输入监控」；蓝牙直连时允许蓝牙访问，并在系统蓝牙设置中配对发射器。
3. 蓝牙直连时，点击连接状态右侧的「安装麦克风」，在系统弹窗中授权安装。设置时声音会短暂中断。随后在 Typeless、Wispr Flow 等语音应用中选择 **MicFlow DJI Mic**，即可使用。音频连接正常时，连接状态右侧仅显示「正常」。

使用 **USB 接收器**时，在语音应用中选择接收器的原生输入（可能显示为 **Wireless Mic Rx**），或使用已切换到接收器的系统默认输入。**MicFlow DJI Mic 仅用于蓝牙直连**；USB 模式不会向它发送音频。切换到 USB 时，如果系统输入仍是 MicFlow DJI Mic，应用会改回 DJI USB 接收器；语音应用单独指定的输入需在该应用中更改。
4. 点击「录制快捷键」，录下语音应用的开始/结束按键；点击「测试当前快捷键」验证。现在短按发射器配对键即可使用。

设置完成后可关闭窗口，MicFlow 会保留在菜单栏。若授权后仍未生效，点击「重新打开应用」。

### 首次打开被 macOS 拦截

当前未公证版本（包括测试版）首次打开时，可能需要以下操作：

- **“无法验证开发者”或“Apple 无法检查其是否包含恶意软件”**：先尝试打开一次，再前往「系统设置 → 隐私与安全性」，在 MicFlow 的拦截提示旁选择「仍要打开」，按系统提示确认。参见 [Apple 的打开说明](https://support.apple.com/zh-cn/102445)。
- **“应用已损坏，无法打开”**：先从本项目 Releases 重新下载，并核对发布页提供的 SHA256 校验值。若确认下载完整、来源可信，仍遇到此提示，可在终端执行下列命令后重新打开：

  ```bash
  xattr -cr /Applications/MicFlow.app
  ```

  此命令只清除指定应用的扩展属性（包含下载隔离标记），不会修复真正损坏的文件。若安装的是独立测试版，请将路径改成实际应用路径，并为含空格的路径加引号。

正式发布流程要求签名和公证；本地测试包仍可能出现上述提示。


## 关于短按电源键

在 `01.01.00.56` 与 `02.03.17.00` 固件的实机抓包测试中（覆盖蓝牙 CH 12、USB Interface 0 全 HID 报告与 USB Interface 6 DUML 心跳），当前硬件组合下短按发射器电源键未向主机上报按键事件，因此现版本仅映射配对键。详见 [DEVELOPMENT.md](DEVELOPMENT.md)。

## 从源码构建与打包

需要 macOS 14+ 与 Xcode Command Line Tools。固定版本的 LC3 源码随项目提供，构建不依赖 Homebrew。

```bash
bash build.sh       # 本地构建（临时签名）
bash tests/run.sh   # 解码与音频编解码测试
```

公开发布需提供 Developer ID 签名与已配置的公证凭据：

```bash
SIGN_IDENTITY="Developer ID Application: …" NOTARY_PROFILE="…" bash release.sh
```

脚本检查运行库兼容性，完成签名、公证和票据装订后才生成发布包。仅供本地检查的未公证包可用 `ALLOW_UNSIGNED_RELEASE=1 bash release.sh`，不可作为正式版本发布。详见 [DEVELOPMENT.md](DEVELOPMENT.md)。

## 致谢与协议参考

感谢 [@theonlin0725](https://github.com/theonlin0725) 在 [PR #1](https://github.com/Lucas-learner/MicFlow/pull/1) 中贡献蓝牙音频与虚拟麦克风功能。

- [saqibnizami/dji-mic-for-wispr-flow](https://github.com/saqibnizami/dji-mic-for-wispr-flow/blob/main/docs/research.md) — USB 接收器 HID 调研
- [jtc268/dji-mic-mini-action-button](https://github.com/jtc268/dji-mic-mini-action-button) — 蓝牙 SPP `55 16` 状态帧解析参考
- [ShadowBitBasher/DJI-Mic-Control](https://github.com/ShadowBitBasher/DJI-Mic-Control/blob/main/PROTOCOL.md) — USB Interface 6 DUML 协议文档
- [google/liblc3](https://github.com/google/liblc3) — 蓝牙 CH 12 48kHz LC3plus 实时音频解码（Apache-2.0）

## 开源协议

[MIT License](LICENSE)。内置 liblc3 使用 [Apache-2.0](vendor/liblc3/LICENSE)。
