<p align="center">
  <img src="assets/github-banner.png" alt="MicFlow — 按一下 DJI Mic Mini，开始 macOS 语音输入" width="1200">
</p>

<p align="center">
  <a href="https://github.com/Lucas-learner/MicFlow/releases/latest"><img src="https://img.shields.io/github/v/release/Lucas-learner/MicFlow?label=Release&color=10C86B&labelColor=131519" alt="最新版本"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-131519?style=flat&logo=apple&logoColor=white" alt="macOS 14+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-131519?style=flat" alt="MIT License"></a>
</p>

<p align="center">
  <strong>简体中文</strong> · <a href="README_EN.md">English</a> · <a href="https://micflow.zhang.sarl">产品官网</a> · <a href="https://github.com/Lucas-learner/MicFlow/releases/latest">下载最新版</a>
</p>

<p align="center">
  把 <strong>DJI Mic Mini</strong> 发射器上的物理配对键，变成任意 macOS 全局快捷键。<br>
  支持 USB 接收器与蓝牙直连，免费开源，所有音频与按键处理均在本地完成。
</p>

---

## 核心特性

- **插上走 USB，拔掉切蓝牙**：默认优先使用 DJI USB 接收器；拔掉后自动切换到已配对的蓝牙发射器，开始和结束都能通过配对键完成。
- **怎么顺手，就怎么录**：支持单键、组合键（如 `⌘ + ⇧ + Space`），以及右 Option、Fn 等单独修饰键。
- **轻巧原生，不打扰工作流**：无需 Karabiner-Elements、DriverKit 系统扩展或额外运行环境。关闭窗口后常驻菜单栏，支持开机自启、静默驻留、插入 USB 自动启动与中英文切换。

适用于 **Wispr Flow · Typeless · Raycast · macOS 听写 · 任意支持快捷键的应用**。

## 两种连接方式

| 对比项 | USB 接收器（推荐） | 蓝牙直连 |
| --- | --- | --- |
| **配对键触发** | 稳定低延迟，即插即用 | 配对 Mac 蓝牙后直接响应 |
| **边录音边再次短按结束** | 完全支持，使用接收器原生音频 | 通过内置「MicFlow DJI Mic」完整支持 |
| **语音应用中的输入** | 接收器原生输入，通常为 `Wireless Mic Rx` | `MicFlow DJI Mic` |
| **所需权限** | 辅助功能 + 输入监控 | 辅助功能 + 蓝牙 |
| **适合场景** | 固定桌面、省心稳定的日常使用 | 移动办公、不想携带接收器 |

已在 DJI Mic Mini 固件 `01.01.00.56` 与 `02.03.17.00` 上实机验证。

## 一分钟完成设置

需要 **macOS 14（Sonoma）或更新版本**。应用已包含所需音频组件，无需安装 Homebrew 或开发工具。

1. **下载并安装**：前往 [Releases](https://github.com/Lucas-learner/MicFlow/releases/latest)，Apple Silicon Mac 选择 `arm64`，Intel Mac 选择 `x86_64`。打开 `.dmg`，将 `MicFlow.app` 拖入「应用程序」后启动。
2. **按引导开启权限**：允许「辅助功能」以发送快捷键。USB 模式还需「输入监控」；蓝牙模式需允许蓝牙访问，并在系统蓝牙设置中配对发射器。
3. **选择正确的麦克风**：
   - **USB 接收器**：在语音应用中选择接收器的原生输入（通常显示为 `Wireless Mic Rx`）。`MicFlow DJI Mic` 在 USB 模式下不接收音频。
   - **蓝牙直连**：点击连接状态右侧的「安装麦克风」并授权一次，安装时声音会短暂中断。随后在语音应用中选择 `MicFlow DJI Mic`。音频正常时，连接状态会显示「正常」。
4. **录下快捷键，开说**：点击「录制快捷键」，录下语音应用的开始/结束按键，再点击「测试当前快捷键」验证。之后短按发射器配对键即可开始或结束语音输入。

设置完成后可关闭窗口，MicFlow 会继续留在菜单栏。若授权后仍未生效，点击「重新打开应用」。

<details>
<summary><strong>首次打开被 macOS 拦截？</strong></summary>

未公证版本（包括测试版）首次打开时，可能需要以下操作：

- **“无法验证开发者”或“Apple 无法检查其是否包含恶意软件”**：先尝试打开一次，再前往「系统设置 → 隐私与安全性」，在 MicFlow 的拦截提示旁选择「仍要打开」。参见 [Apple 的打开说明](https://support.apple.com/zh-cn/102445)。
- **“应用已损坏，无法打开”**：先从本项目 Releases 重新下载，并核对发布页提供的 SHA256 校验值。确认下载完整、来源可信后，在终端执行：

  ```bash
  xattr -cr /Applications/MicFlow.app
  ```

  此命令只清除指定应用的扩展属性（包含下载隔离标记），不会修复真正损坏的文件。独立测试版请使用实际应用路径，并为含空格的路径加引号。

正式发布流程要求签名和公证；本地测试包仍可能出现上述提示。

</details>

## 为什么只支持配对键？

在 `01.01.00.56` 与 `02.03.17.00` 固件的实机测试中，短按发射器电源键不会向电脑发送按键事件，因此当前版本仅映射配对键。完整的蓝牙、USB HID 与音频调研记录见 [DEVELOPMENT.md](DEVELOPMENT.md)。

## 从源码构建

需要 macOS 14+ 与 Xcode Command Line Tools。固定版本的 LC3 源码随项目提供，无需 Homebrew。

```bash
bash build.sh       # 本地构建（临时签名）
bash tests/run.sh   # 解码与音频编解码测试
```

公开发布需提供 Developer ID 签名与已配置的 notarytool 钥匙串：

```bash
SIGN_IDENTITY="Developer ID Application: …" NOTARY_PROFILE="…" bash release.sh
```

发布脚本会检查运行库兼容性，完成签名、公证和票据装订后才生成发布包。`ALLOW_UNSIGNED_RELEASE=1 bash release.sh` 仅供本地打包检查，不可用于正式发布。详见 [DEVELOPMENT.md](DEVELOPMENT.md)。

## 致谢与参考

感谢 [@theonlin0725](https://github.com/theonlin0725) 在 [PR #1](https://github.com/Lucas-learner/MicFlow/pull/1) 中贡献蓝牙音频与虚拟麦克风功能。

- [saqibnizami/dji-mic-for-wispr-flow](https://github.com/saqibnizami/dji-mic-for-wispr-flow/blob/main/docs/research.md) — USB 接收器 HID 调研
- [jtc268/dji-mic-mini-action-button](https://github.com/jtc268/dji-mic-mini-action-button) — 蓝牙 SPP 状态帧解析参考
- [ShadowBitBasher/DJI-Mic-Control](https://github.com/ShadowBitBasher/DJI-Mic-Control/blob/main/PROTOCOL.md) — USB DUML 协议文档
- [google/liblc3](https://github.com/google/liblc3) — 48 kHz LC3plus 实时音频解码（Apache-2.0）

## 开源协议

[MIT License](LICENSE)。内置 liblc3 使用 [Apache-2.0](vendor/liblc3/LICENSE)。

<p align="center">
  <sub><a href="https://micflow.zhang.sarl">官网</a> · <a href="https://github.com/Lucas-learner/MicFlow/releases">Releases</a> · <a href="CHANGELOG.md">更新日志</a> · 欢迎在 GitHub 提交反馈</sub>
</p>
