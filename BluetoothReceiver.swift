import CoreAudio
import Foundation
import IOBluetooth

struct BluetoothMicDevice: Identifiable, Hashable, Sendable {
    let address: String
    let name: String
    let connected: Bool

    var id: String { address }
}

@MainActor
final class BluetoothReceiver {
    private final class ChannelDelegate: NSObject, IOBluetoothRFCOMMChannelDelegate {
        private let onOpen: @MainActor (IOBluetoothRFCOMMChannel, IOReturn) -> Void
        private let onData: @MainActor ([UInt8]) -> Void
        private let onClose: @MainActor (IOBluetoothRFCOMMChannel) -> Void

        init(
            onOpen: @escaping @MainActor (IOBluetoothRFCOMMChannel, IOReturn) -> Void,
            onData: @escaping @MainActor ([UInt8]) -> Void,
            onClose: @escaping @MainActor (IOBluetoothRFCOMMChannel) -> Void
        ) {
            self.onOpen = onOpen
            self.onData = onData
            self.onClose = onClose
        }

        func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
            guard let rfcommChannel else { return }
            MainActor.assumeIsolated { onOpen(rfcommChannel, error) }
        }

        func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!,
                               data dataPointer: UnsafeMutableRawPointer!,
                               length dataLength: Int) {
            guard let dataPointer, dataLength > 0 else { return }
            let bytes = Array(UnsafeBufferPointer(
                start: dataPointer.assumingMemoryBound(to: UInt8.self),
                count: dataLength
            ))
            MainActor.assumeIsolated { onData(bytes) }
        }

        func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
            guard let rfcommChannel else { return }
            MainActor.assumeIsolated { onClose(rfcommChannel) }
        }
    }

    private let update: (String) -> Void
    private let press: (Int) -> Void
    var onRawData: (([UInt8], TimeInterval) -> Void)?
    var onLifecycle: ((String) -> Void)?
    var onAudioFrame: ((ArraySlice<UInt8>, UInt8) -> Void)?
    var onStreamingStopped: (() -> Void)?

    private var targetAddress: String?
    private var targetName = "DJI Mic Mini"
    private var channel: IOBluetoothRFCOMMChannel?
    private var delegate: ChannelDelegate?
    private var decoder = PacketDecoder()
    private var retryTask: Task<Void, Never>?
    private var watchdogTask: Task<Void, Never>?
    private var generation = 0
    private var fastRetries = 0
    private var receivedValidStatus = false
    private var openedAt: TimeInterval?
    private var lastDataAt: TimeInterval?
    private var pausedForAudio = false

    init(update: @escaping (String) -> Void, press: @escaping (Int) -> Void) {
        self.update = update
        self.press = press
    }

    static func pairedDevices() -> [BluetoothMicDevice] {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        return paired.compactMap { device -> BluetoothMicDevice? in
            guard let address = device.addressString, !address.isEmpty else { return nil }
            let name = device.name ?? ""
            let lower = name.lowercased()
            guard lower.contains("dji mic mini") || lower.contains("djimicmini") else { return nil }
            return BluetoothMicDevice(address: address, name: name, connected: device.isConnected())
        }
        .sorted { lhs, rhs in
            if lhs.connected != rhs.connected { return lhs.connected && !rhs.connected }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    func start(address: String, name: String) {
        if targetAddress == address && (channel != nil || retryTask != nil) { return }
        stop()
        targetAddress = address
        targetName = name.isEmpty ? "DJI Mic Mini" : name
        fastRetries = 0
        generation &+= 1
        connect(generation: generation)
    }

    func stop() {
        generation &+= 1
        retryTask?.cancel()
        retryTask = nil
        watchdogTask?.cancel()
        watchdogTask = nil
        closeChannel()
        targetAddress = nil
        decoder = PacketDecoder()
        receivedValidStatus = false
        openedAt = nil
        lastDataAt = nil
        pausedForAudio = false
        onStreamingStopped?()
    }

    private func closeChannel() {
        watchdogTask?.cancel()
        watchdogTask = nil
        if let channel {
            channel.setDelegate(nil)
            channel.close()
        }
        channel = nil
        delegate = nil
        openedAt = nil
        lastDataAt = nil
        pausedForAudio = false
        onStreamingStopped?()
    }

    private func connect(generation: Int) {
        guard generation == self.generation, let address = targetAddress else { return }
        closeChannel()
        decoder = PacketDecoder()
        receivedValidStatus = false

        guard let device = IOBluetoothDevice(addressString: address) else {
            update("未找到已配对的 \(targetName)")
            scheduleRetry(generation: generation, delay: 2.0)
            return
        }
        guard device.isConnected() else {
            update("请在 macOS 蓝牙设置中连接 \(targetName)")
            scheduleRetry(generation: generation, delay: 1.5)
            return
        }

        let channelID = sppChannelID(for: device)
        update("正在连接 \(targetName)…")

        let delegate = ChannelDelegate(
            onOpen: { [weak self] ch, status in
                self?.handleOpen(ch, status: status, generation: generation)
            },
            onData: { [weak self] bytes in
                self?.handleData(bytes, generation: generation)
            },
            onClose: { [weak self] ch in
                self?.handleClose(ch, generation: generation)
            }
        )
        self.delegate = delegate

        var opened: IOBluetoothRFCOMMChannel?
        let result = device.openRFCOMMChannelAsync(&opened, withChannelID: channelID, delegate: delegate)
        if result == kIOReturnSuccess, let opened {
            channel = opened
            return
        }

        self.delegate = nil
        fastRetries += 1
        let delay = fastRetries <= 4 ? 0.6 : 2.0
        update("正在连接 \(targetName)…")
        scheduleRetry(generation: generation, delay: delay)
    }

    private func handleOpen(_ ch: IOBluetoothRFCOMMChannel, status: IOReturn, generation: Int) {
        guard generation == self.generation, ch === channel else {
            ch.setDelegate(nil)
            ch.close()
            return
        }
        guard status == kIOReturnSuccess else {
            closeChannel()
            fastRetries += 1
            let delay = fastRetries <= 4 ? 0.6 : 2.0
            update("正在重连 \(targetName)…")
            scheduleRetry(generation: generation, delay: delay)
            return
        }
        fastRetries = 0
        openedAt = ProcessInfo.processInfo.systemUptime
        lastDataAt = nil
        onLifecycle?("OPEN_OK mtu=\(ch.getMTU())")
        startWatchdog(generation: generation)
        if !receivedValidStatus {
            update("已建立蓝牙通道，等待 \(targetName) 数据…")
        }
    }

    private func handleData(_ bytes: [UInt8], generation: Int) {
        guard generation == self.generation else { return }
        let now = ProcessInfo.processInfo.systemUptime
        lastDataAt = now
        onRawData?(bytes, now)
        let presses = decoder.receive(bytes, now: now, onAudioFrame: onAudioFrame)
        if !receivedValidStatus && decoder.validStatuses > 0 {
            receivedValidStatus = true
            update("蓝牙已连接（\(targetName)），正在监听配对键")
        }
        if presses > 0 {
            press(presses)
        }
    }

    /// DJI Mic Mini suspends RFCOMM CH 12 streaming while macOS holds HFP SCO voice audio open.
    /// Avoid hammering reconnects during active SCO (which destabilizes the Bluetooth link);
    /// instead pause quietly while SCO is active, and cleanly reopen CH 12 once SCO ends.
    private func startWatchdog(generation: Int) {
        watchdogTask?.cancel()
        watchdogTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self, generation == self.generation else { return }
                let audioActive = Self.isBluetoothAudioRunning(name: self.targetName)
                if audioActive {
                    if !self.pausedForAudio {
                        self.pausedForAudio = true
                        self.onLifecycle?("WATCHDOG_PAUSED_FOR_SCO")
                        self.update("检测到外部应用占用了旧蓝牙 HFP 通道：请在语音软件中改选「MicFlow DJI Mic」")
                    }
                    continue
                }
                if self.pausedForAudio {
                    self.pausedForAudio = false
                    self.onLifecycle?("WATCHDOG_RESUMED_REOPEN")
                    self.closeChannel()
                    self.fastRetries = 0
                    self.scheduleRetry(generation: generation, delay: 0.4)
                    return
                }
                let now = ProcessInfo.processInfo.systemUptime
                let stalledAfterData = self.lastDataAt.map { now - $0 >= 2.5 } ?? false
                let stalledAfterOpen = self.lastDataAt == nil && (self.openedAt.map { now - $0 >= 3.0 } ?? false)
                if stalledAfterData || stalledAfterOpen {
                    self.onLifecycle?("WATCHDOG_STALLED_REOPEN")
                    self.closeChannel()
                    self.fastRetries += 1
                    let delay = self.fastRetries <= 2 ? 0.8 : 2.5
                    self.scheduleRetry(generation: generation, delay: delay)
                    return
                }
            }
        }
    }

    private static func isBluetoothAudioRunning(name: String) -> Bool {
        var prop = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &prop, 0, nil, &size) == noErr,
              size > 0 else { return false }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &prop, 0, nil, &size, &devices) == noErr else {
            return false
        }
        let targetLower = name.lowercased()
        for deviceID in devices {
            var inAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            var inSize: UInt32 = 0
            if AudioObjectGetPropertyDataSize(deviceID, &inAddr, 0, nil, &inSize) != noErr || inSize == 0 {
                continue
            }
            var nameAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceNameCFString,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var cfName: Unmanaged<CFString>?
            var nSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(deviceID, &nameAddr, 0, nil, &nSize, &cfName) == noErr,
                  let devName = cfName?.takeRetainedValue() as String? else { continue }
            let devLower = devName.lowercased()
            guard devLower == targetLower || devLower.contains("dji mic mini") else { continue }

            var runAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var running: UInt32 = 0
            var rSize = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(deviceID, &runAddr, 0, nil, &rSize, &running) == noErr, running != 0 {
                return true
            }
        }
        return false
    }

    private func handleClose(_ ch: IOBluetoothRFCOMMChannel, generation: Int) {
        guard generation == self.generation, ch === channel else { return }
        onLifecycle?("CLOSED_BY_PEER")
        closeChannel()
        update("\(targetName) 蓝牙已断开，正在等待重连…")
        scheduleRetry(generation: generation, delay: 1.5)
    }

    private func scheduleRetry(generation: Int, delay: Double) {
        retryTask?.cancel()
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(delay * 1000)))
            guard !Task.isCancelled else { return }
            self?.retryTask = nil
            self?.connect(generation: generation)
        }
    }

    /// Resolve only the standard Serial Port Profile (UUID 0x1101) RFCOMM channel.
    /// Never open proprietary DJI channels (0xE003 / 0xE004), which can lock up the transmitter.
    private func sppChannelID(for device: IOBluetoothDevice) -> BluetoothRFCOMMChannelID {
        let sppUUID = IOBluetoothSDPUUID(uuid16: BluetoothSDPUUID16(kBluetoothSDPUUID16ServiceClassSerialPort.rawValue))
        if let services = device.services as? [IOBluetoothSDPServiceRecord] {
            for service in services {
                if let sppUUID, service.hasService(from: [sppUUID]) {
                    var chID: BluetoothRFCOMMChannelID = 0
                    if service.getRFCOMMChannelID(&chID) == kIOReturnSuccess, chID > 0 {
                        return chID
                    }
                }
            }
        }
        return 12
    }
}
