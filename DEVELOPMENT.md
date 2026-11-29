# MicFlow 开发记录

2026-11-29 · 当前版本 0.6.1

## 开发与实机验证记录

1. **打通蓝牙直连（`IOBluetooth` RFCOMM CH 12）。**
   - 早期通过 POSIX 打开 `/dev/cu.DJIMicMini-*` 串口始终收到 0 字节。
   - 改用 macOS 原生 `IOBluetooth` 直连标准 SPP 通道（UUID `0x1101`，RFCOMM Channel 12），首次打开若返回 `0xe00002bc` 自动短延迟重试即可稳定收到 ~28 KB/s 的 `AA ... A5` 数据流，并在其中解出 22 字节 `55 16` 状态包。
   - **实机验证通过两版固件**：`01.01.00.56` 与最新 `02.03.17.00`，短按配对键均稳定产生 `b[12]: 00 -> 01 -> 00`（~110ms 脉冲）。
   - **关键踩坑**：绝不可打开设备 SDP 暴露的另外两个私有 RFCOMM 通道（CH 10 `0xE003` / CH 11 `0xE004`），同时打开会导致发射器固件卡死（需长按电源键 ~20 秒硬关机恢复）；应用仅连接 SPP 通道，并在停止、切换模式和退出时优雅关闭通道。
2. **打通 USB 接收器。**
   - 原装接收器（`0x2ca3:0x4011`）通过 HID Interface 0 将发射器配对键短按上报为 Consumer Control 音量键事件（`0x0C / 0xE9, 0xEA`）。在 `02.03.17.00` 固件下同样正常工作。
3. **深入验证短按电源键（蓝牙 & USB）。**
   - 蓝牙模式：在 `01.01.00.56` 和 `02.03.17.00` 固件下、无论 HFP SCO 是否激活，短按电源键时 RFCOMM CH 12 全部 22 字节、控制载荷与 CoreAudio 均无变化。
   - USB 模式：通过 macOS 原生 `IOUSBHost` 无 root 打开 USB Interface 6（Bulk IN `0x86` / OUT `0x06`），已可实时解析 DUML v2 心跳（含 `nc_enabled`、电量、连接掩码）并可下发 `0x000f=ON`（`f6: 0x18 -> 0x98`）。但在「Mic Mini TX + Mic Mini 2 USB 接收器（`02.03.17.00`）」实机组合下，短按发射器电源键既不切换黄灯，Interface 0（全 HID）与 Interface 6（全 DUML）也均无任何变化，因此当前版本未强行提供电源键映射。
4. **更名为 MicFlow。**
   - 应用名、可执行文件、Bundle ID（`local.lucas.micflow`）与窗口标题统一改为 `MicFlow`，启动时自动从旧版 `local.lucas.djiminishortcuts` 迁移已录制的快捷键配置。蓝牙模式不再强制要求「输入监控」权限。
5. **攻克纯蓝牙直连 HFP 录音冲突（48 kHz LC3plus 解码 + 原生 CoreAudio 虚拟麦克风）。**
   - 通过抓包分析 RFCOMM CH 12 的 125 字节帧，确认其内部同时携带交织状态字节（`b[6..11]`）与未加密的 **48 kHz / 5 ms / 111 字节 LC3plus 音频帧（`b[13..123]`，序列号 `b[12]`）**。
   - 原本在纯蓝牙模式下打开系统 `DJI Mic Mini` 麦克风会拉起 16 kHz HFP eSCO，导致发射器单核 DSP 切换管线并暂停 CH 12 帧输出，从而无法在录音中再次短按配对键结束输入。
   - 新增原生 C CoreAudio `AudioServerPlugIn` 虚拟麦克风驱动（`driver/MicFlowAudio.c`，设备名 `MicFlow DJI Mic`，声明为 48 kHz USB 传输类型以避免语音听写软件触发蓝牙降级）与 `liblc3` 实时解码桥接（`LC3Shim.c` / `BluetoothAudioBridge.swift`），彻底跳过 HFP SCO：纯蓝牙下既可获得 48 kHz 高清拾音，又可全程按配对键自由开始与结束输入。
   - 同时增加自动防抢占保护：当 macOS 误将无扬声器的 `DJI Mic Mini` HFP 设备设为系统默认输出时自动切回真实扬声器，防止系统提示音误拉起 HFP SCO。

## 构建与授权

最低系统版本为 macOS 14，固定版本的 `liblc3` 源码已随项目提供，无需安装 Homebrew。使用 `bash build.sh` 构建 `build/MicFlow.app`（内置 `liblc3.1.dylib` 与 `MicFlowAudio.driver`）。临时签名的应用更新或改名后，若 macOS 保留旧授权记录，请在系统设置中移除旧条目并重新添加 `build/MicFlow.app`。

启动和构建方法见 [README.md](README.md)。

## 发布要求

- LC3 固定为 vendor/liblc3 中的 v1.1.3，源码、许可证和上游提交记录随项目保存；应用中打包许可证。
- 应用、HAL 驱动、解码库均以 macOS 14 为最低部署版本。build.sh 的 ARCH 可设为 arm64 或 x86_64，发布包按架构命名。
- 开发构建用临时签名；release.sh 默认要求 SIGN_IDENTITY（Developer ID Application）与 NOTARY_PROFILE（已配置的 notarytool 钥匙串配置）。凭据由发布者提供，不存入项目。
- 发布脚本先测试、构建、检查依赖，再公证应用并装订票据，最后打包、公证 DMG。没有凭据时默认失败；发布者明确选择未公证分发时，使用 ALLOW_UNSIGNED_RELEASE=1，并在 Release 中标明临时签名、未公证及首次打开步骤。
- 首次蓝牙使用由应用安装内置 HAL 组件，等待设备出现；用户在语音软件中选 MicFlow DJI Mic。用户无需安装开发工具或解码库。
- UI 仅展示连接状态和必要操作；安装完成后弹窗说明语音应用中的输入选择；正常时在连接状态右侧显示「正常」，未安装或故障时才显示安装、更新或修复动作。
- USB 模式使用 DJI 原生音频输入（例如 Wireless Mic Rx），不向虚拟设备送音频。默认输入仍是 MicFlow DJI Mic 时切回 DJI USB 输入；语音应用固定选择的输入需在该应用中切换。
- 权限设置期间保留跨进程的首页显示标记，授权后重新打开优先显示首页；明确重开携带 --show-main-window，日常静默启动设置保留。

独立测试构建：`TEST_BUILD=1 bash build.sh`，生成 `build/MicFlow Test.app`。其 Bundle ID、名称和可执行文件均与正式版独立；请勿同时运行多个版本争用蓝牙连接。
