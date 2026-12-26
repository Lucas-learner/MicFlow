import AppKit
import ApplicationServices
import SwiftUI

enum InputSource: String, CaseIterable {
    case auto = "自动（优先 USB）"
    case usb = "仅 USB 接收器"
    case bluetooth = "仅蓝牙直连"

    static func fromStored(_ raw: String?) -> InputSource {
        switch raw {
        case InputSource.auto.rawValue:
            return .auto
        case InputSource.usb.rawValue, "USB 接收器":
            return .usb
        case InputSource.bluetooth.rawValue, "蓝牙直连", "蓝牙直连（测试）":
            return .bluetooth
        default:
            return .auto
        }
    }
}

enum ActiveTransport: Equatable {
    case usb
    case bluetooth
}

enum ShortcutKey {
    static let namesZH: [UInt16: String] = [
        36: "回车", 48: "Tab", 49: "空格", 51: "退格", 53: "Esc", 71: "清除",
        76: "数字键盘回车", 114: "Help", 115: "Home", 116: "Page Up",
        117: "Delete", 119: "End", 121: "Page Down", 123: "←", 124: "→",
        125: "↓", 126: "↑", 63: "Fn"
    ].merging(Dictionary(uniqueKeysWithValues:
        zip([122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90],
            (1...20).map { "F\($0)" })
    ), uniquingKeysWith: { existing, _ in existing })

    static let namesEN: [UInt16: String] = [
        36: "Return", 48: "Tab", 49: "Space", 51: "Backspace", 53: "Esc", 71: "Clear",
        76: "Keypad Enter", 114: "Help", 115: "Home", 116: "Page Up",
        117: "Delete", 119: "End", 121: "Page Down", 123: "←", 124: "→",
        125: "↓", 126: "↑", 63: "Fn"
    ].merging(Dictionary(uniqueKeysWithValues:
        zip([122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90],
            (1...20).map { "F\($0)" })
    ), uniquingKeysWith: { existing, _ in existing })

    static let modifiers: [UInt16: NSEvent.ModifierFlags] = [
        54: .command, 55: .command, 56: .shift, 60: .shift,
        58: .option, 61: .option, 59: .control, 62: .control, 63: .function
    ]
    // IOKit's device-specific modifier bits distinguish left from right.
    static let modifierSideMasks: [UInt16: UInt64] = [
        54: 0x10, 55: 0x08, 56: 0x02, 60: 0x04,
        58: 0x20, 61: 0x40, 59: 0x01, 62: 0x2000
    ]
    static let modifierNamesZH: [UInt16: String] = [
        54: "右 Command", 55: "左 Command", 56: "左 Shift", 60: "右 Shift",
        58: "左 Option", 61: "右 Option", 59: "左 Control", 62: "右 Control", 63: "Fn"
    ]
    static let modifierNamesEN: [UInt16: String] = [
        54: "Right Command", 55: "Left Command", 56: "Left Shift", 60: "Right Shift",
        58: "Left Option", 61: "Right Option", 59: "Left Control", 62: "Right Control", 63: "Fn"
    ]

    static func name(for code: UInt16, characters: String? = nil, zh: Bool = true) -> String {
        let modNames = zh ? modifierNamesZH : modifierNamesEN
        let keyNames = zh ? namesZH : namesEN
        if let label = modNames[code] ?? keyNames[code] { return label }
        if let characters, !characters.isEmpty,
           characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) &&
               !(0xe000...0xf8ff).contains($0.value) }) {
            return characters.uppercased()
        }
        let letters = zip([0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35,
                           12, 15, 1, 17, 32, 9, 13, 7, 16, 6], "ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return letters.first { $0.0 == Int(code) }.map { String($0.1) } ?? (zh ? "按键 \(code)" : "Key \(code)")
    }
}

/// A recordable keyboard shortcut. Click 1 keeps using the legacy @AppStorage fields
/// for backward compatibility; clicks 2...4 are stored as a JSON map.
struct Shortcut: Codable, Equatable {
    var keyCode: Int = -1
    var command = false
    var control = false
    var option = false
    var shift = false
    var name: String = ""
    var isSet: Bool { UInt16(exactly: keyCode) != nil }
}

/// Groups raw button presses into single/double/triple/quadruple clicks.
/// Each press (re)arms a quiet-window timer; when no further press arrives within
/// `window`, the accumulated click count is fired once. Distinguishing click counts
/// inherently adds up to `window` of latency to a single click.
@MainActor
final class ClickAggregator {
    var window: TimeInterval = 0.4
    let maxClicks: Int
    private let onFire: (Int) -> Void
    private var count = 0
    private var generation = 0

    init(maxClicks: Int = 4, onFire: @escaping (Int) -> Void) {
        self.maxClicks = maxClicks
        self.onFire = onFire
    }

    func register(_ presses: Int) {
        guard presses > 0 else { return }
        count = min(count + presses, maxClicks)
        generation += 1
        let gen = generation
        let delay = window
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, gen == self.generation else { return }
            let clicks = self.count
            self.count = 0
            self.onFire(clicks)
        }
    }
}

@MainActor
final class Monitor: ObservableObject {
    @Published var source: InputSource = .auto {
        didSet {
            guard source != oldValue else { return }
            UserDefaults.standard.set(source.rawValue, forKey: "inputSource")
            update()
        }
    }
    @Published var language: AppLanguage = .system {
        didSet {
            guard language != oldValue else { return }
            UserDefaults.standard.set(language.rawValue, forKey: "appLanguage")
            updateShortcutLabel()
        }
    }
    @Published var paused = false {
        didSet {
            guard paused != oldValue else { return }
            updateConnection()
        }
    }
    @Published var selectedBluetoothAddress = "" {
        didSet {
            if selectedBluetoothAddress != oldValue { updateConnection() }
        }
    }
    @Published private(set) var bluetoothDevices: [BluetoothMicDevice] = []
    @Published private(set) var usbDevicePresent = false
    @Published private(set) var activeTransport: ActiveTransport?
    @Published private(set) var status = "等待连接"
    @Published private(set) var inputAllowed = false
    @Published private(set) var sendingAllowed = false
    @Published var showingSettings = false
    @Published private(set) var pulseActive = false
    @Published var launchAtLogin = LaunchSettings.launchAtLoginEnabled
    @Published var usbAutoLaunch = LaunchSettings.usbAutoLaunchEnabled
    @Published var launchError = ""

    private var pollTask: Task<Void, Never>?
    private var pulseTask: Task<Void, Never>?

    var l10n: L10n { L10n(lang: language) }
    var localizedStatus: String { l10n.translateStatus(status) }

    var needsInputPermission: Bool {
        source == .usb || (source == .auto && usbDevicePresent)
    }
    var permissionsReady: Bool {
        sendingAllowed && (!needsInputPermission || inputAllowed)
    }
    var missingPermissionsSummary: String {
        var missing: [String] = []
        if !sendingAllowed { missing.append(l10n.t("发送快捷键（辅助功能）", "Accessibility")) }
        if needsInputPermission && !inputAllowed { missing.append(l10n.t("输入监控", "Input Monitoring")) }
        return missing.joined(separator: l10n.t("、", ", "))
    }
    var menuBarSymbol: String {
        if !permissionsReady { return "exclamationmark.triangle" }
        if paused { return "mic.slash" }
        if pulseActive { return "waveform" }
        if activeTransport != nil { return "mic.fill" }
        return "mic"
    }

    var menuBarIconImage: NSImage {
        MenuBarIcon.render(
            active: activeTransport != nil && !paused,
            pulsing: pulseActive,
            paused: paused,
            needsPermission: !permissionsReady
        )
    }

    @Published var mappingStatus = ""
    @Published private(set) var recordingShortcut = false
    @Published private(set) var shortcutLabel = ""
    @Published private(set) var testingShortcut = false

    @AppStorage("keyCode") private var keyCode = -1
    var hasShortcut: Bool { UInt16(exactly: keyCode) != nil }
    var singleShortcut: Shortcut {
        Shortcut(keyCode: keyCode, command: command, control: control, option: option, shift: shift, name: shortcutKeyName)
    }
    func shortcut(forClick click: Int) -> Shortcut {
        click == 1 ? singleShortcut : (multiClickShortcuts[click] ?? Shortcut())
    }
    var editingShortcutSet: Bool { shortcut(forClick: editingClick).isSet }
    func setShortcut(_ sc: Shortcut, forClick click: Int) {
        if click == 1 {
            keyCode = sc.keyCode; command = sc.command; control = sc.control
            option = sc.option; shift = sc.shift; shortcutKeyName = sc.name
        } else {
            multiClickShortcuts[click] = sc.isSet ? sc : nil
        }
    }
    private func persistMultiClickShortcuts() {
        let stringKeyed = Dictionary(uniqueKeysWithValues: multiClickShortcuts.map { (String($0.key), $0.value) })
        if let data = try? JSONEncoder().encode(stringKeyed) {
            UserDefaults.standard.set(data, forKey: multiClickKey)
        }
    }
    private func loadMultiClickShortcuts() {
        guard let data = UserDefaults.standard.data(forKey: multiClickKey),
              let stringKeyed = try? JSONDecoder().decode([String: Shortcut].self, from: data) else { return }
        multiClickShortcuts = Dictionary(uniqueKeysWithValues: stringKeyed.compactMap { key, value in
            Int(key).map { ($0, value) }
        })
    }
    @AppStorage("command") var command = false
    @AppStorage("control") var control = false
    @AppStorage("option") var option = false
    @AppStorage("shift") var shift = false
    @AppStorage("shortcutKeyName") private var shortcutKeyName = ""
    @AppStorage("multiClickEnabled") var multiClickEnabled = false
    @Published var editingClick: Int = 1 {
        didSet { if editingClick != oldValue { updateShortcutLabel() } }
    }
    @Published var multiClickShortcuts: [Int: Shortcut] = [:] {
        didSet { persistMultiClickShortcuts() }
    }
    private let multiClickKey = "multiClickShortcuts"
    @AppStorage("menuBarPulse") var menuBarPulse = true
    @AppStorage("launchSilently") var launchSilently = false
    @AppStorage("showMainWindowAfterPermissionSetup") private var showMainWindowAfterPermissionSetup = false

    var shouldOpenMainWindowOnLaunch: Bool {
        CommandLine.arguments.contains("--show-main-window") || showMainWindowAfterPermissionSetup
            || !launchSilently || !permissionsReady || !hasShortcut
    }

    func mainWindowWasOpened() {
        // Keep the request across the system's terminate-and-relaunch flow until
        // a window has actually been presented with the new permissions.
        if permissionsReady { showMainWindowAfterPermissionSetup = false }
    }

    private var shortcutMonitor: Any?
    private var testMonitor: Any?
    private var testID: Int64?
    private var shortcutTask: Task<Void, Never>?
    private var pendingShortcuts: [(down: CGEvent, up: CGEvent)] = []
    private var singleModifier: UInt16?
    private var sawModifierChord = false
    private var terminationObserver: NSObjectProtocol?

    private var activeBluetoothAddress: String?
    private let selectedBluetoothKey = "bluetoothDeviceAddress"
    let audioBridge = BluetoothAudioBridge()

    private lazy var usb = USBReceiver(
        update: { [weak self] status in self?.status = status },
        press: { [weak self] in self?.registerPresses(1) }
    )
    private lazy var bluetooth: BluetoothReceiver = {
        let receiver = BluetoothReceiver(
            update: { [weak self] status in self?.status = status },
            press: { [weak self] count in
                self?.registerPresses(count)
            }
        )
        receiver.onAudioFrame = { [weak self] lc3Slice, seq in
            self?.audioBridge.feedLC3Frame(lc3Slice, sequence: seq)
        }
        receiver.onStreamingStopped = { [weak self] in
            self?.audioBridge.stopStreaming()
        }
        return receiver
    }()
    private lazy var clickAggregator = ClickAggregator { [weak self] clicks in
        self?.dispatchClick(clicks)
    }

    init() {
        migrateLegacyPreferencesIfNeeded()
        source = InputSource.fromStored(UserDefaults.standard.string(forKey: "inputSource"))
        language = AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "") ?? .system
        if !hasShortcut && UserDefaults.standard.bool(forKey: "sendShortcut") {
            keyCode = 79
        }
        loadMultiClickShortcuts()
        updateShortcutLabel()
        // Populate permissions and device presence synchronously so frame 0 has no warning flash.
        update(refreshLoginStatus: true)
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopAll() }
        }
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.update()
            }
        }
    }

    private func migrateLegacyPreferencesIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "migratedFromLegacyShortcuts") else { return }
        defaults.set(true, forKey: "migratedFromLegacyShortcuts")
        guard let legacy = UserDefaults(suiteName: "local.lucas.djiminishortcuts") else { return }
        if defaults.object(forKey: "keyCode") == nil, let legacyCode = legacy.object(forKey: "keyCode") as? Int {
            defaults.set(legacyCode, forKey: "keyCode")
            defaults.set(legacy.bool(forKey: "command"), forKey: "command")
            defaults.set(legacy.bool(forKey: "control"), forKey: "control")
            defaults.set(legacy.bool(forKey: "option"), forKey: "option")
            defaults.set(legacy.bool(forKey: "shift"), forKey: "shift")
            if let name = legacy.string(forKey: "shortcutKeyName") {
                defaults.set(name, forKey: "shortcutKeyName")
            }
        }
    }

    func stopAll() {
        audioBridge.configureRouting(bluetooth: false, preferUSB: false)
        audioBridge.stopStreaming()
        usb.stop()
        bluetooth.stop()
        activeTransport = nil
        activeBluetoothAddress = nil
    }

    func update(refreshLoginStatus: Bool = false) {
        let canRead = USBReceiver.hasPermission
        let canSend = AXIsProcessTrusted() || CGPreflightPostEventAccess()
        if inputAllowed != canRead { inputAllowed = canRead }
        if sendingAllowed != canSend { sendingAllowed = canSend }

        let usbPresent = USBReceiver.isDevicePresent()
        if usbDevicePresent != usbPresent { usbDevicePresent = usbPresent }

        if source == .bluetooth || source == .auto {
            let devices = BluetoothReceiver.pairedDevices()
            if bluetoothDevices != devices { bluetoothDevices = devices }
            let addresses = devices.map(\.address)
            if !addresses.contains(selectedBluetoothAddress) {
                let saved = UserDefaults.standard.string(forKey: selectedBluetoothKey)
                let selected = saved.flatMap { addresses.contains($0) ? $0 : nil } ?? devices.first?.address ?? ""
                if selectedBluetoothAddress != selected { selectedBluetoothAddress = selected }
            }
        }

        if let loginEnabled = refreshLoginStatus ? LaunchSettings.launchAtLoginEnabled : nil,
           launchAtLogin != loginEnabled {
            launchAtLogin = loginEnabled
        }
        let usbLaunchEnabled = LaunchSettings.usbAutoLaunchEnabled
        if usbAutoLaunch != usbLaunchEnabled { usbAutoLaunch = usbLaunchEnabled }

        updateConnection()
        if !permissionsReady { showMainWindowAfterPermissionSetup = true }
    }

    func refreshLaunchServices() {
        launchAtLogin = LaunchSettings.launchAtLoginEnabled
        usbAutoLaunch = LaunchSettings.usbAutoLaunchEnabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        if let err = LaunchSettings.setLaunchAtLogin(enabled) {
            launchError = l10n.t("开机自启设置失败：\(err)", "Launch at login failed: \(err)")
        } else {
            launchError = ""
        }
        launchAtLogin = LaunchSettings.launchAtLoginEnabled
    }

    func setUSBAutoLaunch(_ enabled: Bool) {
        if let err = LaunchSettings.setUSBAutoLaunch(enabled) {
            launchError = l10n.t("USB 自动启动设置失败：\(err)", "USB auto-launch failed: \(err)")
        } else {
            launchError = ""
        }
        usbAutoLaunch = LaunchSettings.usbAutoLaunchEnabled
    }

    func closeSettings() {
        update()
        showingSettings = false
    }

    func relaunchApp() {
        stopAll()
        let url = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = ["--show-main-window"]
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }

    private func resolveDesiredConnection() -> (ActiveTransport?, String?) {
        guard !paused else {
            status = "已暂停监听"
            return (nil, nil)
        }
        guard sendingAllowed else {
            status = "等待授权「发送快捷键」权限"
            return (nil, nil)
        }

        switch source {
        case .usb:
            guard inputAllowed else {
                status = "监听 USB 接收器需要「输入监控」权限"
                return (nil, nil)
            }
            return (.usb, nil)

        case .bluetooth:
            guard !selectedBluetoothAddress.isEmpty else {
                status = "请在 macOS 蓝牙设置中配对并连接 DJI Mic Mini"
                return (nil, nil)
            }
            return (.bluetooth, selectedBluetoothAddress)

        case .auto:
            if usbDevicePresent {
                if inputAllowed {
                    return (.usb, nil)
                }
                if let connectedBT = preferredConnectedBluetoothAddress() {
                    return (.bluetooth, connectedBT)
                }
                status = "检测到 USB 接收器，请授权「输入监控」权限"
                return (nil, nil)
            }
            if let connectedBT = preferredConnectedBluetoothAddress() {
                return (.bluetooth, connectedBT)
            }
            status = "等待连接 DJI Mic Mini（USB 接收器或蓝牙）"
            return (nil, nil)
        }
    }

    private func preferredConnectedBluetoothAddress() -> String? {
        if !selectedBluetoothAddress.isEmpty,
           let dev = bluetoothDevices.first(where: { $0.address == selectedBluetoothAddress && $0.connected }) {
            return dev.address
        }
        return bluetoothDevices.first(where: \.connected)?.address
    }

    private func updateConnection() {
        let (desiredTransport, desiredAddress) = resolveDesiredConnection()
        let preferUSB = source == .usb || (source == .auto && usbDevicePresent && desiredTransport != .bluetooth)
        if activeTransport == desiredTransport && activeBluetoothAddress == desiredAddress && activeTransport != nil {
            audioBridge.configureRouting(bluetooth: desiredTransport == .bluetooth, preferUSB: preferUSB)
            return
        }

        if activeTransport != nil {
            stopAll()
        }
        audioBridge.configureRouting(bluetooth: desiredTransport == .bluetooth, preferUSB: preferUSB)
        guard let desiredTransport else { return }

        switch desiredTransport {
        case .usb:
            if usb.start() { activeTransport = .usb }
        case .bluetooth:
            guard let desiredAddress else { return }
            let name = bluetoothDevices.first(where: { $0.address == desiredAddress })?.name ?? "DJI Mic Mini"
            UserDefaults.standard.set(desiredAddress, forKey: selectedBluetoothKey)
            activeTransport = .bluetooth
            activeBluetoothAddress = desiredAddress
            bluetooth.start(address: desiredAddress, name: name)
        }
    }

    private func registerPresses(_ count: Int) {
        guard count > 0, !paused, permissionsReady,
              hasShortcut, !recordingShortcut, !testingShortcut else { return }
        if menuBarPulse { triggerPulse() }
        if multiClickEnabled {
            clickAggregator.register(count)
        } else {
            for _ in 0..<count { dispatchClick(1) }
        }
    }

    /// Fire the shortcut mapped to a click count. Click 1 is the primary (voice) trigger;
    /// higher counts fire only when explicitly mapped, so an accidental double-click never
    /// double-toggles the single-click action.
    private func dispatchClick(_ clicks: Int) {
        let sc = shortcut(forClick: clicks)
        guard sc.isSet else { return }
        postShortcut(sc)
    }

    private func triggerPulse() {
        pulseTask?.cancel()
        pulseActive = true
        pulseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.pulseActive = false
        }
    }

    func openInputMonitoringSettings() {
        showMainWindowAfterPermissionSetup = true
        if !USBReceiver.hasPermission { USBReceiver.requestPermission() }
        openSettings("Privacy_ListenEvent")
    }

    func requestShortcutPermission() {
        showMainWindowAfterPermissionSetup = true
        if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
        if !AXIsProcessTrusted() && !CGPreflightPostEventAccess() { openSettings("Privacy_Accessibility") }
        update()
    }

    private func openSettings(_ anchor: String) {
        let destinations = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)",
            "x-apple.systempreferences:com.apple.preference.security?\(anchor)"
        ]
        _ = destinations.compactMap { URL(string: $0) }.contains { NSWorkspace.shared.open($0) }
    }

    func startShortcutRecording() {
        guard !recordingShortcut else { return }
        singleModifier = nil
        sawModifierChord = false
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.recordShortcut(event) ?? false }
            return consumed ? nil : event
        }
        recordingShortcut = shortcutMonitor != nil
    }

    func cancelShortcutRecording() {
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
        shortcutMonitor = nil
        recordingShortcut = false
    }

    private func recordShortcut(_ event: NSEvent) -> Bool {
        if event.type == .keyDown {
            guard !event.isARepeat else { return true }
            let flags = event.modifierFlags
            saveShortcut(code: event.keyCode, flags: flags,
                         name: ShortcutKey.name(for: event.keyCode, characters: event.charactersIgnoringModifiers, zh: language.isChinese))
            return true
        }

        guard let flag = ShortcutKey.modifiers[event.keyCode] else { return false }
        if event.modifierFlags.contains(flag) {
            if singleModifier != nil && singleModifier != event.keyCode { sawModifierChord = true }
            if !sawModifierChord { singleModifier = event.keyCode }
        } else if singleModifier == event.keyCode && !sawModifierChord {
            saveShortcut(code: event.keyCode, flags: [], name: ShortcutKey.name(for: event.keyCode, zh: language.isChinese))
        }
        return false
    }

    private func saveShortcut(code: UInt16, flags: NSEvent.ModifierFlags, name: String) {
        let sc = Shortcut(keyCode: Int(code), command: flags.contains(.command),
                          control: flags.contains(.control), option: flags.contains(.option),
                          shift: flags.contains(.shift), name: name)
        setShortcut(sc, forClick: editingClick)
        cancelShortcutRecording()
        updateShortcutLabel()
        mappingStatus = ""
    }

    private func updateShortcutLabel() {
        shortcutLabel = label(for: shortcut(forClick: editingClick))
    }

    func label(for sc: Shortcut) -> String {
        guard let code = UInt16(exactly: sc.keyCode) else {
            return l10n.t("未设置", "Not Set")
        }
        let modifiers: [String] = [(sc.control, "⌃"), (sc.option, "⌥"), (sc.shift, "⇧"), (sc.command, "⌘")]
            .compactMap { enabled, symbol in enabled ? symbol : nil }
        let localizedBuiltin = (language.isChinese ? ShortcutKey.modifierNamesZH[code] ?? ShortcutKey.namesZH[code]
                                : ShortcutKey.modifierNamesEN[code] ?? ShortcutKey.namesEN[code])
        let name = localizedBuiltin ?? (sc.name.isEmpty
            ? ShortcutKey.name(for: code, zh: language.isChinese)
            : sc.name)
        return (modifiers + [name]).joined(separator: " + ")
    }

    func clickName(_ click: Int) -> String {
        switch click {
        case 1: return l10n.t("单击", "Single")
        case 2: return l10n.t("双击", "Double")
        case 3: return l10n.t("三击", "Triple")
        default: return l10n.t("四击", "Quadruple")
        }
    }

    func testShortcut() {
        let sc = shortcut(forClick: editingClick)
        guard sc.isSet, !testingShortcut, !recordingShortcut else { return }
        guard AXIsProcessTrusted() || CGPreflightPostEventAccess() else {
            mappingStatus = l10n.t("macOS 未授予发送键盘事件的权限，请先完成授权", "Grant Accessibility permission before testing")
            return
        }

        let id = Int64.random(in: 1...Int64.max)
        testID = id
        testingShortcut = true
        var receivedPress = false
        testMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated {
                guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) == id else { return }
                if event.type == .keyDown ||
                    (event.type == .flagsChanged && ShortcutKey.modifiers[event.keyCode]
                        .map { event.modifierFlags.contains($0) } == true) {
                    receivedPress = true
                } else if receivedPress {
                    let msg = self?.l10n.t("测试通过：系统已送达按下和松开事件", "Passed: key down & up delivered") ?? ""
                    self?.finishTest(id, status: msg)
                }
            }
            return event
        }

        mappingStatus = l10n.t("正在测试，请保持本窗口在前台", "Testing — keep this window focused")
        postShortcut(sc, testID: id)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            let msg = self?.l10n.t("未在本窗口收到完整按键，请保持本窗口在前台再试", "Key event not received — keep this window focused and retry") ?? ""
            self?.finishTest(id, status: msg)
        }
    }

    private func finishTest(_ id: Int64, status: String) {
        guard testID == id else { return }
        if let testMonitor { NSEvent.removeMonitor(testMonitor) }
        testMonitor = nil
        testID = nil
        testingShortcut = false
        mappingStatus = status
    }

    private func postShortcut(_ shortcut: Shortcut, testID: Int64? = nil) {
        guard AXIsProcessTrusted() || CGPreflightPostEventAccess() else {
            mappingStatus = l10n.t("已识别配对键，macOS 尚未允许发送键盘事件", "Button detected, but Accessibility permission is missing")
            return
        }
        guard let code = UInt16(exactly: shortcut.keyCode),
              let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        else {
            mappingStatus = l10n.t("无法生成这个快捷键", "Unable to build shortcut event")
            return
        }

        var flags: CGEventFlags = []
        if shortcut.command { flags.insert(.maskCommand) }
        if shortcut.control { flags.insert(.maskControl) }
        if shortcut.option { flags.insert(.maskAlternate) }
        if shortcut.shift { flags.insert(.maskShift) }
        if let modifier = ShortcutKey.modifiers[code] {
            down.type = .flagsChanged
            up.type = .flagsChanged
            let side = ShortcutKey.modifierSideMasks[code] ?? 0
            let physicalFlags = CGEventSource.flagsState(.hidSystemState).rawValue
            down.flags = CGEventFlags(rawValue: physicalFlags | UInt64(modifier.rawValue) | side)
            up.flags = CGEventFlags(rawValue: physicalFlags)
        } else {
            down.flags = flags
            up.flags = flags
        }
        if let testID {
            down.setIntegerValueField(.eventSourceUserData, value: testID)
            up.setIntegerValueField(.eventSourceUserData, value: testID)
        }

        pendingShortcuts.append((down, up))
        guard shortcutTask == nil else { return }
        shortcutTask = Task { @MainActor [weak self] in
            while let self, !self.pendingShortcuts.isEmpty {
                let events = self.pendingShortcuts.removeFirst()
                events.down.post(tap: .cghidEventTap)
                try? await Task.sleep(for: .milliseconds(65))
                events.up.post(tap: .cghidEventTap)
            }
            self?.shortcutTask = nil
        }
    }
}

private struct SettingsSheet: View {
    @ObservedObject var monitor: Monitor

    var body: some View {
        let l = monitor.l10n
        VStack(spacing: 0) {
            Form {
                Section(l.t("通用与启动", "General & Startup")) {
                    Picker(l.t("语言", "Language"), selection: $monitor.language) {
                        ForEach(AppLanguage.allCases, id: \.self) { lang in
                            Text(lang.displayName(in: monitor.language)).tag(lang)
                        }
                    }
                    Toggle(l.t("开机自动启动", "Launch at Login"), isOn: Binding(
                        get: { monitor.launchAtLogin },
                        set: { monitor.setLaunchAtLogin($0) }
                    ))
                    Toggle(l.t("启动时仅驻留菜单栏（不弹主窗口）", "Start Silently in Menu Bar"),
                           isOn: $monitor.launchSilently)
                    Toggle(l.t("插入 USB 接收器时自动启动", "Auto-Launch on USB Receiver Plug-In"), isOn: Binding(
                        get: { monitor.usbAutoLaunch },
                        set: { monitor.setUSBAutoLaunch($0) }
                    ))
                    Toggle(l.t("触发快捷键时菜单栏图标闪烁反馈", "Pulse Menu Bar Icon on Trigger"),
                           isOn: $monitor.menuBarPulse)
                    Text(l.t("若尚未完成权限或快捷键设置，启动时仍会自动弹出主窗口。USB 自动启动通过 macOS 原生 launchd 实现，零后台常驻。",
                             "The main window still opens if permissions or shortcut are unset. USB auto-launch uses native launchd with zero background process."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !monitor.launchError.isEmpty {
                        Text(monitor.launchError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section(l.t("权限授权", "Permissions")) {
                    permissionRow(
                        number: 1,
                        title: l.t("发送快捷键", "Send Shortcuts (Accessibility)"),
                        detail: l.t("在「辅助功能 / 设备控制与数据访问」中允许发送按键。", "Allow MicFlow to post keyboard shortcuts."),
                        complete: monitor.sendingAllowed,
                        optional: false,
                        open: monitor.requestShortcutPermission
                    )
                    permissionRow(
                        number: 2,
                        title: l.t("输入监控（USB 接收器需要）", "Input Monitoring (USB Only)"),
                        detail: l.t("读取 USB 接收器按键时需要；仅用蓝牙直连可跳过。", "Required for USB receiver; optional for Bluetooth."),
                        complete: monitor.inputAllowed,
                        optional: !monitor.needsInputPermission,
                        open: monitor.openInputMonitoringSettings
                    )
                    if !monitor.permissionsReady {
                        Text(l.t("若已在系统设置勾选但此处仍未变绿，点下方「重新打开应用」即可生效。",
                                 "If already enabled in System Settings without updating, click Relaunch App."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Section(l.t("蓝牙麦克风", "Bluetooth microphone")) {
                    if monitor.audioBridge.isDriverInstalled {
                        HStack {
                            Text(l.t("音频组件", "Audio component"))
                                .font(.callout)
                            Spacer()
                            Button(l.t("移除", "Remove"), role: .destructive) {
                                monitor.audioBridge.uninstallDriver()
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if !monitor.permissionsReady {
                    Button(l.t("重新打开应用", "Relaunch App"), action: monitor.relaunchApp)
                }
                Spacer()
                Button(l.t("完成", "Done"), action: monitor.closeSettings)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .frame(width: 490, height: 540)
    }

    private func permissionRow(number: Int, title: String, detail: String,
                               complete: Bool, optional: Bool, open: @escaping () -> Void) -> some View {
        let l = monitor.l10n
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: complete ? "checkmark.circle.fill" : "\(number).circle")
                .foregroundStyle(complete ? Color.green : Color.secondary)
                .font(.title3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if complete {
                Text(l.t("已允许", "Allowed")).font(.caption).foregroundStyle(.secondary)
            } else {
                Button(optional ? l.t("去设置", "Settings") : l.t("打开设置", "Open Settings"), action: open)
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct MainView: View {
    @ObservedObject var monitor: Monitor
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let l = monitor.l10n
        Form {
            if !monitor.permissionsReady {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(l.t("需要授权「\(monitor.missingPermissionsSummary)」后才能使用快捷键",
                                     "Grant \(monitor.missingPermissionsSummary) to enable shortcuts"))
                                .font(.callout.weight(.medium))
                            Text(l.t("勾选系统权限后若未自动生效，点「重新打开应用」即可。",
                                     "If already enabled in System Settings, click Relaunch App."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                if !monitor.sendingAllowed {
                                    Button(l.t("授权发送快捷键", "Grant Accessibility"), action: monitor.requestShortcutPermission)
                                }
                                if monitor.needsInputPermission && !monitor.inputAllowed {
                                    Button(l.t("授权输入监控", "Grant Input Monitoring"), action: monitor.openInputMonitoringSettings)
                                }
                                Button(l.t("重新打开应用", "Relaunch App"), action: monitor.relaunchApp)
                            }
                        }
                    }
                }
            }

            Section(l.t("连接", "Connection")) {
                Picker(l.t("连接方式", "Mode"), selection: $monitor.source) {
                    ForEach(InputSource.allCases, id: \.self) { mode in
                        Text(l.inputSourceName(mode)).tag(mode)
                    }
                }
                if (monitor.source == .bluetooth || monitor.source == .auto) && monitor.bluetoothDevices.count > 1 {
                    Picker(l.t("优先蓝牙发射器", "Bluetooth Transmitter"), selection: $monitor.selectedBluetoothAddress) {
                        ForEach(monitor.bluetoothDevices) { device in
                            Text(device.name).tag(device.address)
                        }
                    }
                }
                HStack(spacing: 12) {
                    Text(monitor.localizedStatus).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    if monitor.source != .usb && monitor.activeTransport != .usb {
                        BluetoothAudioStatus(monitor: monitor, audioBridge: monitor.audioBridge)
                    }
                }

            }

            Section(l.t("配对键快捷键", "Link Button Shortcut")) {
                Toggle(l.t("启用多击映射（单击 / 双击 / 三击 / 四击）",
                           "Enable multi-click mapping (single / double / triple / quadruple)"),
                       isOn: $monitor.multiClickEnabled)
                if monitor.multiClickEnabled {
                    Picker(l.t("编辑点击", "Editing click"), selection: $monitor.editingClick) {
                        Text(l.t("单击", "Single")).tag(1)
                        Text(l.t("双击", "Double")).tag(2)
                        Text(l.t("三击", "Triple")).tag(3)
                        Text(l.t("四击", "Quadruple")).tag(4)
                    }
                    .pickerStyle(.segmented)
                    ForEach(1...4, id: \.self) { click in
                        LabeledContent(monitor.clickName(click),
                                       value: monitor.label(for: monitor.shortcut(forClick: click)))
                            .font(.caption)
                            .foregroundStyle(click == monitor.editingClick ? .primary : .secondary)
                    }
                    Text(l.t("多击判定需等待约 0.4 秒静默窗口，单击会略有延迟。未映射的连击不会触发单击动作。",
                             "Multi-click detection waits for a ~0.4s quiet window, adding slight latency to a single click. Unmapped click counts do not fall back to the single-click action."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                LabeledContent(l.t("当前快捷键", "Current Shortcut"), value: monitor.shortcutLabel)
                if monitor.recordingShortcut {
                    Text(l.t("请按下一个键或一组组合键。松开单独的修饰键也可以录制。",
                             "Press any key, chord, or release a single modifier key."))
                        .foregroundStyle(.secondary)
                    Button(l.t("取消录制", "Cancel"), action: monitor.cancelShortcutRecording)
                } else {
                    HStack {
                        Button(l.t("录制快捷键", "Record Shortcut"), action: monitor.startShortcutRecording)
                        Spacer()
                        Button(l.t("测试当前快捷键", "Test Shortcut"), action: monitor.testShortcut)
                            .disabled(!monitor.editingShortcutSet || monitor.testingShortcut || !monitor.sendingAllowed)
                    }
                }
                if !monitor.mappingStatus.isEmpty {
                    Text(monitor.mappingStatus).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                HStack {
                    Button(l.t("退出", "Quit")) { NSApp.terminate(nil) }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        monitor.showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .frame(width: 26, height: 24)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(l.t("设置", "Settings"))
                    .help(l.t("设置", "Settings"))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .background(.bar)
        }
        .frame(minWidth: 480, minHeight: 390)
        .sheet(isPresented: $monitor.showingSettings) {
            SettingsSheet(monitor: monitor)
        }
        .onDisappear(perform: monitor.cancelShortcutRecording)
        .onChange(of: monitor.multiClickEnabled) { _, enabled in
            if !enabled { monitor.editingClick = 1 }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { monitor.update() }
            else { monitor.cancelShortcutRecording() }
        }
    }
}

private struct BluetoothAudioStatus: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var audioBridge: BluetoothAudioBridge

    var body: some View {
        let l = monitor.l10n
        Group {
            if audioBridge.isInstalling {
                Text(l.t("正在设置…", "Setting up…"))
                    .foregroundStyle(.secondary)
            } else if audioBridge.isDriverInstalled {
                if audioBridge.isStreaming {
                    Text(l.t("正常", "Normal"))
                        .foregroundStyle(.secondary)
                }
            } else {
                Button(actionTitle(l)) {
                    audioBridge.installDriver()
                }
            }
        }
        .alert(l.t("蓝牙麦克风已就绪", "Bluetooth microphone ready"), isPresented: $audioBridge.showingInputSelection) {
            Button(l.t("完成", "Done"), role: .cancel) {}
        } message: {
            Text(l.t("请在语音应用中选择「MicFlow DJI Mic」。", "Select “MicFlow DJI Mic” in your dictation app."))
        }
        .alert(l.t("设置未完成", "Setup incomplete"), isPresented: Binding(
            get: { !audioBridge.isInstalling && !audioBridge.driverStatusMessage.isEmpty },
            set: { if !$0 { audioBridge.driverStatusMessage = "" } }
        )) {
            Button(l.t("好", "OK"), role: .cancel) { audioBridge.driverStatusMessage = "" }
        } message: {
            Text(l.translateStatus(audioBridge.driverStatusMessage))
        }
    }

    private func actionTitle(_ l: L10n) -> String {
        if !audioBridge.isComponentOnDisk {
            return l.t("安装麦克风", "Install Microphone")
        }
        return audioBridge.driverNeedsUpdate
            ? l.t("更新麦克风", "Update Microphone")
            : l.t("修复麦克风", "Repair Microphone")
    }
}

private enum MenuBarIcon {
    static func render(active: Bool, pulsing: Bool, paused: Bool, needsPermission: Bool) -> NSImage {
        let size = NSSize(width: 20, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let alpha: CGFloat = paused ? 0.42 : (active || pulsing ? 1.0 : 0.72)
            let color = NSColor.black.withAlphaComponent(alpha).cgColor
            ctx.setFillColor(color)

            // Left trigger dot
            let dotSize: CGFloat = pulsing ? 3.2 : 2.6
            ctx.fillEllipse(in: CGRect(x: 1.6, y: (rect.height - dotSize) / 2, width: dotSize, height: dotSize))

            // 3 slanted flow bars matching MicFlow logo E
            ctx.saveGState()
            ctx.translateBy(x: 11.4, y: rect.height / 2)
            ctx.concatenate(CGAffineTransform(a: 1, b: 0, c: 0.21, d: 1, tx: 0, ty: 0))
            let scaleY: CGFloat = pulsing ? 1.15 : 1.0
            let w: CGFloat = pulsing ? 2.2 : 2.0
            let bars: [(x: CGFloat, h: CGFloat)] = [
                (-3.6, 7.6 * scaleY),
                (0.0, 11.8 * scaleY),
                (3.6, 6.2 * scaleY),
            ]
            for b in bars {
                let h = min(b.h, 14.5)
                let r = CGRect(x: b.x - w / 2, y: -h / 2, width: w, height: h)
                ctx.addPath(CGPath(roundedRect: r, cornerWidth: w / 2, cornerHeight: w / 2, transform: nil))
                ctx.fillPath()
            }
            ctx.restoreGState()

            // Small warning indicator badge at top-right if permissions are missing
            if needsPermission {
                ctx.setFillColor(NSColor.black.cgColor)
                ctx.fillEllipse(in: CGRect(x: rect.width - 4.4, y: rect.height - 4.4, width: 3.6, height: 3.6))
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    var didHandleLaunch = false
    var pendingReopen = false
    var onReopen: (() -> Void)?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let onReopen { onReopen() } else { pendingReopen = true }
        return true
    }
}

@main
struct MicFlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var monitor = Monitor()
    @Environment(\.openWindow) private var openWindow

    init() {
        LaunchSettings.runUSBTriggerIfNeeded()
    }

    var body: some Scene {
        let l = monitor.l10n
        MenuBarExtra {
            Text(monitor.localizedStatus)
            Text("\(l.t("配对键", "Link Button")) → \(monitor.shortcutLabel)")
            Divider()
            if !monitor.permissionsReady {
                Button(l.t("⚠ 需要完成权限授权…", "⚠ Permissions Required…")) {
                    openMainWindow(openSettingsSheet: false)
                }
                Button(l.t("重新打开应用", "Relaunch App")) {
                    monitor.relaunchApp()
                }
                Divider()
            }
            Button(monitor.paused ? l.t("恢复监听", "Resume Listening") : l.t("暂停监听", "Pause Listening")) {
                monitor.paused.toggle()
            }
            Menu("\(l.t("连接方式", "Mode"))：\(l.inputSourceName(monitor.source))") {
                ForEach(InputSource.allCases, id: \.self) { mode in
                    Button {
                        monitor.source = mode
                    } label: {
                        if monitor.source == mode {
                            Label(l.inputSourceName(mode), systemImage: "checkmark")
                        } else {
                            Text(l.inputSourceName(mode))
                        }
                    }
                }
            }
            Divider()
            Button(l.t("打开 MicFlow…", "Open MicFlow…")) {
                openMainWindow(openSettingsSheet: false)
            }
            Button(l.t("偏好设置…", "Settings…")) {
                openMainWindow(openSettingsSheet: true)
            }
            .keyboardShortcut(",", modifiers: .command)
            Divider()
            Button(l.t("退出", "Quit")) {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(nsImage: monitor.menuBarIconImage)
                .accessibilityLabel(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "MicFlow")
                .onAppear {
                    guard !appDelegate.didHandleLaunch else { return }
                    appDelegate.didHandleLaunch = true
                    appDelegate.onReopen = {
                        openMainWindow(openSettingsSheet: false)
                    }
                    if monitor.shouldOpenMainWindowOnLaunch || appDelegate.pendingReopen {
                        appDelegate.pendingReopen = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            openMainWindow(openSettingsSheet: false)
                        }
                    }
                }
        }

        Window(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "MicFlow", id: "main") {
            MainView(monitor: monitor)
        }
        .defaultSize(width: 500, height: 430)
    }

    private func openMainWindow(openSettingsSheet: Bool) {
        if openSettingsSheet { monitor.showingSettings = true }
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        monitor.mainWindowWasOpened()
    }
}
