# MicFlow 开发记录

2026-11-28 · 当前版本 0.4.0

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

## 构建与授权

最低系统版本为 macOS 14。使用 `bash build.sh` 构建 `build/MicFlow.app`。临时签名的应用更新或改名后，若 macOS 保留旧授权记录，请在系统设置中移除旧条目并重新添加 `build/MicFlow.app`。

启动和构建方法见 [README.md](README.md)。
