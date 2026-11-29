import Foundation

enum AppLanguage: String, CaseIterable {
    case system
    case zhHans = "zh-Hans"
    case en

    var isChinese: Bool {
        switch self {
        case .zhHans:
            return true
        case .en:
            return false
        case .system:
            return Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") ?? false
        }
    }

    func displayName(in current: AppLanguage) -> String {
        switch self {
        case .system:
            return current.isChinese ? "跟随系统" : "System Default"
        case .zhHans:
            return "简体中文"
        case .en:
            return "English"
        }
    }
}

struct L10n {
    let lang: AppLanguage
    var zh: Bool { lang.isChinese }

    func t(_ cn: String, _ en: String) -> String {
        zh ? cn : en
    }

    func inputSourceName(_ source: InputSource) -> String {
        switch source {
        case .auto: return t("自动（优先 USB）", "Auto (USB First)")
        case .usb: return t("仅 USB 接收器", "USB Receiver Only")
        case .bluetooth: return t("仅蓝牙直连", "Bluetooth Only")
        }
    }

    func translateStatus(_ raw: String) -> String {
        if raw.hasSuffix(" 已连接") {
            let name = raw.dropLast(" 已连接".count)
            return t(raw, "\(name) connected")
        }
        if raw.hasPrefix("蓝牙已连接（"), raw.hasSuffix("），正在监听配对键") {
            let name = raw.dropFirst("蓝牙已连接（".count).dropLast("），正在监听配对键".count)
            return t("\(name) 已连接", "\(name) connected")
        }
        if raw == "USB 接收器已连接，正在监听配对键" { return t("USB 已连接", "USB connected") }
        if raw.hasPrefix("已建立蓝牙通道，等待 "), raw.hasSuffix(" 数据…") {
            let name = raw.dropFirst("已建立蓝牙通道，等待 ".count).dropLast(" 数据…".count)
            return t("\(name) 已连接", "\(name) connected")
        }
        if raw.hasSuffix(" 蓝牙已断开，正在等待重连…") { return t("正在重连…", "Reconnecting…") }
        guard !zh else { return raw }
        let map: [(String, String)] = [
            ("正在设置，请在系统弹窗中授权…", "Setting up — approve the system prompt…"),
            ("设置完成", "Setup complete"),
            ("未能启动麦克风，请重新打开应用后重试", "Microphone unavailable. Relaunch the app and try again."),
            ("设置未完成，请重试", "Setup failed. Please try again."),
            ("正在移除…", "Removing…"),
            ("已移除", "Removed"),
            ("移除未完成，请重试", "Removal failed. Please try again."),
            ("请将语音应用的麦克风切换为「MicFlow DJI Mic」", "Select “MicFlow DJI Mic” in your dictation app"),
            ("等待连接 DJI Mic Mini（USB 接收器或蓝牙）", "Waiting for DJI Mic Mini (USB or Bluetooth)"),
            ("等待 DJI USB 接收器", "Waiting for DJI USB Receiver"),
            ("USB 接收器已连接，正在监听配对键", "USB receiver connected — listening for link button"),
            ("监听接收器需要「输入监控」权限", "Input Monitoring permission required for USB receiver"),
            ("监听 USB 接收器需要「输入监控」权限", "Input Monitoring permission required for USB receiver"),
            ("检测到 USB 接收器，请授权「输入监控」权限", "USB receiver detected — grant Input Monitoring permission"),
            ("等待授权「发送快捷键」权限", "Accessibility permission required to send shortcuts"),
            ("请在 macOS 蓝牙设置中配对并连接 DJI Mic Mini", "Pair and connect DJI Mic Mini in macOS Bluetooth Settings"),
            ("已暂停监听", "Listening paused"),
            ("蓝牙录音中（结束后自动恢复配对键监听）", "Bluetooth mic recording (link button resumes after)"),
            ("检测到外部应用占用了旧蓝牙 HFP 通道：请在语音软件中改选「MicFlow DJI Mic」", "External app opened Bluetooth HFP — select \"MicFlow DJI Mic\" in your dictation app"),
            ("等待连接", "Waiting for connection"),
        ]
        for (cn, en) in map where raw == cn { return en }
        if raw.hasPrefix("蓝牙已连接（") && raw.hasSuffix("），正在监听配对键") {
            let name = raw.dropFirst("蓝牙已连接（".count).dropLast("），正在监听配对键".count)
            return "Bluetooth connected (\(name)) — listening for link button"
        }
        if raw.hasPrefix("正在连接 ") {
            let name = raw.dropFirst("正在连接 ".count).trimmingCharacters(in: CharacterSet(charactersIn: "…"))
            return "Connecting to \(name)…"
        }
        if raw.hasPrefix("正在重连 ") {
            let name = raw.dropFirst("正在重连 ".count).trimmingCharacters(in: CharacterSet(charactersIn: "…"))
            return "Reconnecting to \(name)…"
        }
        if raw.hasPrefix("请在 macOS 蓝牙设置中连接 ") {
            let name = raw.dropFirst("请在 macOS 蓝牙设置中连接 ".count)
            return "Connect \(name) in macOS Bluetooth Settings"
        }
        if raw.hasPrefix("已建立蓝牙通道，等待 ") {
            return "Bluetooth channel open, waiting for data…"
        }
        if raw.hasSuffix(" 蓝牙已断开，正在等待重连…") {
            let name = raw.dropLast(" 蓝牙已断开，正在等待重连…".count)
            return "\(name) disconnected, waiting to reconnect…"
        }
        return raw
    }
}
