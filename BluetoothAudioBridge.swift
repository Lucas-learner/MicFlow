import CoreAudio
import Foundation
import os

/// Real-time LC3plus (48 kHz, 5 ms, 111 bytes/frame) decoder & CoreAudio virtual mic feeder.
/// Decodes DJI Mic Mini's RFCOMM CH 12 audio stream and feeds PCM into "MicFlow DJI Mic"
/// (MicFlowAudio.driver) so macOS dictation apps record 48 kHz audio WITHOUT opening HFP SCO.
@MainActor
final class BluetoothAudioBridge: ObservableObject {
    static let virtualDeviceUID = "MicFlowDJIMic_UID"
    static let virtualDeviceName = "MicFlow DJI Mic"
    static let installedDriverPath = "/Library/Audio/Plug-Ins/HAL/MicFlowAudio.driver"

    @Published private(set) var isDriverInstalled = false
    @Published private(set) var isInstalling = false
    @Published private(set) var isComponentOnDisk = false
    @Published var showingInputSelection = false
    @Published private(set) var driverNeedsUpdate = false
    @Published private(set) var isVirtualMicDefaultInput = false
    @Published private(set) var isStreaming = false
    @Published private(set) var inputLevel: Float = 0
    @Published var driverStatusMessage = ""

    private final class RTBuffer {
        static let capacity = 16384 // ~341 ms @ 48 kHz
        static let mask = capacity - 1
        static let primeThreshold = 1440 // 30 ms initial jitter cushion (CH12 bursts 25 ms)
        static let maxFillThreshold = 5760 // 120 ms drift cap
        static let targetTrimFill = 2400 // 50 ms trim target

        private var lock = os_unfair_lock_s()
        private var ring = [Float](repeating: 0, count: capacity)
        private var readIdx = 0
        private var writeIdx = 0
        private var available = 0
        private var primed = false
        private var latestRMS: Float = 0

        func reset() {
            os_unfair_lock_lock(&lock)
            readIdx = 0
            writeIdx = 0
            available = 0
            primed = false
            latestRMS = 0
            os_unfair_lock_unlock(&lock)
        }

        func push(samples: UnsafePointer<Float>, count: Int, gain: Float) -> Float {
            var sumSq: Float = 0
            os_unfair_lock_lock(&lock)
            for i in 0..<count {
                let raw = samples[i]
                sumSq += raw * raw
                // Gain boost with smooth tanh soft limiter so lapel speech sits at a crisp dictation level.
                let boosted = tanhf(raw * gain)
                ring[writeIdx] = boosted
                writeIdx = (writeIdx + 1) & Self.mask
                if available < Self.capacity {
                    available += 1
                } else {
                    readIdx = (readIdx + 1) & Self.mask
                }
            }
            // Clock-drift guard: if TX runs slightly faster than Mac's clock, trim excess backlog smoothly.
            if available > Self.maxFillThreshold {
                let drop = available - Self.targetTrimFill
                readIdx = (readIdx + drop) & Self.mask
                available -= drop
            }
            if !primed && available >= Self.primeThreshold {
                primed = true
            }
            let rms = sqrtf(sumSq / Float(max(1, count)))
            latestRMS = rms
            os_unfair_lock_unlock(&lock)
            return rms
        }

        /// Called on CoreAudio real-time output thread — zero allocations.
        func popStereoInterleaved(into outPtr: UnsafeMutablePointer<Float>, frames: Int) {
            os_unfair_lock_lock(&lock)
            if !primed || available == 0 {
                os_unfair_lock_unlock(&lock)
                memset(outPtr, 0, frames * 2 * MemoryLayout<Float>.size)
                return
            }
            let toRead = min(frames, available)
            for i in 0..<toRead {
                let s = ring[readIdx]
                readIdx = (readIdx + 1) & Self.mask
                outPtr[i * 2] = s
                outPtr[i * 2 + 1] = s
            }
            available -= toRead
            if toRead < frames {
                // Smoothly zero tail on underrun and re-prime so there are no crackles.
                memset(outPtr.advanced(by: toRead * 2), 0, (frames - toRead) * 2 * MemoryLayout<Float>.size)
                primed = false
            }
            os_unfair_lock_unlock(&lock)
        }

        func consumeLatestRMS() -> Float {
            os_unfair_lock_lock(&lock)
            let v = latestRMS
            latestRMS = 0
            os_unfair_lock_unlock(&lock)
            return v
        }
    }

    private let rtBuffer = RTBuffer()
    private var lc3Decoder: OpaquePointer?
    private var lastSequence: UInt8?
    private var pcmScratch = [Float](repeating: 0, count: 240)

    private var virtualDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private var outputRunning = false
    private var lastFrameAt: TimeInterval = 0
    private var meterTask: Task<Void, Never>?
    private var devicesListenerInstalled = false
    private var bluetoothMode = false
    private var preferUSBInput = false

    init() {
        lc3Decoder = micflow_lc3_create()
        refreshAudioDeviceState()
        ensureDefaultOutputIsNotDJIHFP()
        installCoreAudioListeners()
        startMeterLoop()
    }

    deinit {
        if let dec = lc3Decoder {
            micflow_lc3_destroy(dec)
        }
    }

    func feedLC3Frame(_ slice: ArraySlice<UInt8>, sequence: UInt8) {
        guard bluetoothMode, let dec = lc3Decoder, slice.count == 111 else { return }

        // Packet-loss concealment if any 5 ms packet was skipped over Bluetooth.
        if let prev = lastSequence {
            let delta = Int((sequence &- prev))
            if delta > 1 && delta <= 5 {
                for _ in 0..<(delta - 1) {
                    if micflow_lc3_decode_float(dec, nil, 0, &pcmScratch) >= 0 {
                        pcmScratch.withUnsafeBufferPointer { buf in
                            if let base = buf.baseAddress {
                                _ = rtBuffer.push(samples: base, count: 240, gain: 3.5)
                            }
                        }
                    }
                }
            }
        }
        lastSequence = sequence

        let status: Int32 = slice.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return -1 }
            return micflow_lc3_decode_float(dec, base, slice.count, &pcmScratch)
        }
        guard status >= 0 else { return }

        pcmScratch.withUnsafeBufferPointer { buf in
            if let base = buf.baseAddress {
                _ = rtBuffer.push(samples: base, count: 240, gain: 3.5)
            }
        }

        lastFrameAt = ProcessInfo.processInfo.systemUptime
        if !outputRunning && virtualDeviceID != kAudioObjectUnknown {
            startOutputIO()
        }
    }

    func stopStreaming() {
        stopOutputIO()
        rtBuffer.reset()
        lastSequence = nil
        lastFrameAt = 0
        inputLevel = 0
    }

    /// USB uses the receiver's native audio input. Keep virtual audio and HFP
    /// protection scoped to Bluetooth, independently of shortcut permissions.
    func configureRouting(bluetooth: Bool, preferUSB: Bool) {
        bluetoothMode = bluetooth
        preferUSBInput = preferUSB
        if !bluetooth { stopStreaming() }
        refreshAudioDeviceState()
    }

    private static func componentVersion(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return info["CFBundleVersion"] as? String
    }

    func refreshAudioDeviceState() {
        let devID = Self.findVirtualMicDeviceID()
        let changed = (devID != virtualDeviceID)
        if changed && outputRunning {
            stopOutputIO()
        }
        virtualDeviceID = devID
        isDriverInstalled = (devID != kAudioObjectUnknown)
        isComponentOnDisk = FileManager.default.fileExists(atPath: Self.installedDriverPath)
        let installed = Self.componentVersion(at: URL(fileURLWithPath: Self.installedDriverPath))
        let bundled = Bundle.main.resourceURL.flatMap { Self.componentVersion(at: $0.appendingPathComponent("MicFlowAudio.driver")) }
        // Loading failures are not updates. Only an actually newer bundled version is an update.
        driverNeedsUpdate = installed.flatMap { current in
            bundled.map { current.compare($0, options: .numeric) == .orderedAscending }
        } ?? false
        isVirtualMicDefaultInput = (devID != kAudioObjectUnknown) && (Self.defaultInputDeviceID() == devID)
        if preferUSBInput && isVirtualMicDefaultInput,
           let usbInput = Self.findDJIUSBInputDeviceID() {
            var input = usbInput
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultInputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                          UInt32(MemoryLayout<AudioDeviceID>.size), &input) == noErr {
                isVirtualMicDefaultInput = false
            }
        }
        ensureDefaultOutputIsNotDJIHFP()

        if bluetoothMode && isDriverInstalled && !outputRunning && (ProcessInfo.processInfo.systemUptime - lastFrameAt) < 0.5 {
            startOutputIO()
        }
    }

    func setAsDefaultInput() {
        guard bluetoothMode else { return }
        refreshAudioDeviceState()
        guard virtualDeviceID != kAudioObjectUnknown else {
            driverStatusMessage = "未检测到 MicFlow DJI Mic，请先安装/更新虚拟麦克风驱动"
            return
        }
        var devID = virtualDeviceID
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let err = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &devID
        )
        if err == noErr {
            isVirtualMicDefaultInput = true
            ensureDefaultOutputIsNotDJIHFP()
            driverStatusMessage = "已将系统默认麦克风切换为 MicFlow DJI Mic（48 kHz，零冲突）"
        } else {
            driverStatusMessage = "切换默认麦克风失败（OSStatus \(err)）"
        }
    }

    /// DJI Mic Mini TX has no physical speaker, but macOS often auto-selects its fake HFP output
    /// as the system default output. Any notification chime / dictation beep sent there opens HFP SCO
    /// and silences CH 12. Automatically move default output back to Built-in Speakers / real output.
    func ensureDefaultOutputIsNotDJIHFP() {
        guard bluetoothMode && isDriverInstalled else { return }
        let currentOut = Self.defaultOutputDeviceID(system: false)
        let currentSysOut = Self.defaultOutputDeviceID(system: true)
        let outIsDJI = Self.isDJIBTDevice(currentOut)
        let sysOutIsDJI = Self.isDJIBTDevice(currentSysOut)
        guard outIsDJI || sysOutIsDJI else { return }

        guard let fallback = Self.findBestRealOutputDeviceID() else { return }
        if outIsDJI {
            var dev = fallback
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &dev)
        }
        if sysOutIsDJI {
            var dev = fallback
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &dev)
        }
    }

    func installDriver() {
        guard !isInstalling else { return }
        guard let bundledDriver = Bundle.main.resourceURL?.appendingPathComponent("MicFlowAudio.driver"),
              FileManager.default.fileExists(atPath: bundledDriver.path) else {
            driverStatusMessage = "设置未完成，请重试"
            return
        }
        isInstalling = true
        driverStatusMessage = "正在设置，请在系统弹窗中授权…"
        let src = bundledDriver.path.replacingOccurrences(of: "'", with: "'\\''")
        let dst = Self.installedDriverPath
        Task { [weak self] in
            // Stage the complete bundle before replacing the installed copy.
            let shellCmd = "set -e; mkdir -p /Library/Audio/Plug-Ins/HAL; stage=$(mktemp -d /Library/Audio/Plug-Ins/HAL/.micflow.XXXXXX); trap 'rm -rf \"$stage\"' EXIT; cp -R '\(src)' \"$stage/MicFlowAudio.driver\"; chown -R root:wheel \"$stage\"; chmod -R 755 \"$stage\"; rm -rf '\(dst)'; mv \"$stage/MicFlowAudio.driver\" '\(dst)'; killall -9 coreaudiod || true"
            let errorText = await Task.detached(priority: .userInitiated) {
                Self.runAdminShellScript(shellCmd)
            }.value
            guard let self else { return }
            defer { self.isInstalling = false }
            guard errorText == nil else {
                self.driverStatusMessage = "设置未完成，请重试"
                return
            }
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(500))
                self.refreshAudioDeviceState()
                if self.isDriverInstalled {
                    self.setAsDefaultInput()
                    self.driverStatusMessage = ""
                    self.showingInputSelection = self.bluetoothMode
                    return
                }
            }
            self.driverStatusMessage = "未能启动麦克风，请重新打开应用后重试"
        }
    }

    func uninstallDriver() {
        guard !isInstalling else { return }
        isInstalling = true
        driverStatusMessage = "正在移除…"
        stopOutputIO()
        let dst = Self.installedDriverPath
        Task { [weak self] in
            let errorText = await Task.detached(priority: .userInitiated) {
                Self.runAdminShellScript("rm -rf '\(dst)' && killall -9 coreaudiod")
            }.value
            try? await Task.sleep(for: .seconds(2))
            guard let self else { return }
            self.refreshAudioDeviceState()
            self.isInstalling = false
            self.driverStatusMessage = errorText == nil ? "" : "移除未完成，请重试"
        }
    }

    // MARK: - CoreAudio Output IO

    private func startOutputIO() {
        guard bluetoothMode, !outputRunning, virtualDeviceID != kAudioObjectUnknown else { return }
        let devID = virtualDeviceID
        let context = Unmanaged.passUnretained(rtBuffer).toOpaque()
        var procID: AudioDeviceIOProcID?
        let createErr = AudioDeviceCreateIOProcID(devID, { _, _, _, _, outOutputData, _, inClientData in
            guard let inClientData else { return noErr }
            let buf = Unmanaged<RTBuffer>.fromOpaque(inClientData).takeUnretainedValue()
            let abl = UnsafeMutableAudioBufferListPointer(outOutputData)
            if let first = abl.first, let mData = first.mData {
                let channels = max(1, Int(first.mNumberChannels))
                let frames = Int(first.mDataByteSize) / (channels * MemoryLayout<Float>.size)
                if channels == 2 && frames > 0 {
                    buf.popStereoInterleaved(into: mData.assumingMemoryBound(to: Float.self), frames: frames)
                } else if frames > 0 {
                    memset(mData, 0, Int(first.mDataByteSize))
                }
            }
            return noErr
        }, context, &procID)

        guard createErr == noErr, let procID else { return }
        let startErr = AudioDeviceStart(devID, procID)
        if startErr != noErr {
            AudioDeviceDestroyIOProcID(devID, procID)
            return
        }
        ioProcID = procID
        outputRunning = true
        isStreaming = true
    }

    private func stopOutputIO() {
        guard outputRunning else { return }
        let devID = virtualDeviceID
        if let procID = ioProcID, devID != kAudioObjectUnknown {
            AudioDeviceStop(devID, procID)
            AudioDeviceDestroyIOProcID(devID, procID)
        }
        ioProcID = nil
        outputRunning = false
        isStreaming = false
    }

    private func startMeterLoop() {
        meterTask?.cancel()
        meterTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled, let self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if self.outputRunning && (now - self.lastFrameAt) > 1.0 {
                    self.stopOutputIO()
                    self.rtBuffer.reset()
                    self.inputLevel = 0
                } else if self.outputRunning {
                    let rms = self.rtBuffer.consumeLatestRMS()
                    // Map speech RMS (~0.002..0.15) to 0..1 visual meter cleanly.
                    let normalized = min(1.0, max(0.0, log10f(1.0 + rms * 60.0) / log10f(10.0)))
                    self.inputLevel = self.inputLevel * 0.45 + normalized * 0.55
                } else if self.inputLevel > 0.001 {
                    self.inputLevel = 0
                }
            }
        }
    }

    private func installCoreAudioListeners() {
        guard !devicesListenerInstalled else { return }
        devicesListenerInstalled = true
        var devAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devAddr, .main) { [weak self] _, _ in
            Task { @MainActor in self?.refreshAudioDeviceState() }
        }
        var defInAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defInAddr, .main) { [weak self] _, _ in
            Task { @MainActor in self?.refreshAudioDeviceState() }
        }
        var defOutAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defOutAddr, .main) { [weak self] _, _ in
            Task { @MainActor in self?.ensureDefaultOutputIsNotDJIHFP() }
        }
    }

    // MARK: - CoreAudio Query Helpers

    private static func findVirtualMicDeviceID() -> AudioDeviceID {
        var uid: CFString = virtualDeviceUID as CFString
        var deviceID: AudioDeviceID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = withUnsafePointer(to: &uid) { uidPtr in
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &addr,
                UInt32(MemoryLayout<CFString>.size),
                uidPtr,
                &size,
                &deviceID
            )
        }
        return status == noErr ? deviceID : kAudioObjectUnknown
    }

    private static func defaultInputDeviceID() -> AudioDeviceID {
        var deviceID: AudioDeviceID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID)
        return status == noErr ? deviceID : kAudioObjectUnknown
    }

    private static func defaultOutputDeviceID(system: Bool) -> AudioDeviceID {
        var deviceID: AudioDeviceID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: system ? kAudioHardwarePropertyDefaultSystemOutputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID)
        return status == noErr ? deviceID : kAudioObjectUnknown
    }

    private static func deviceName(_ id: AudioDeviceID) -> String {
        guard id != kAudioObjectUnknown else { return "" }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfName: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &cfName) == noErr,
              let name = cfName?.takeRetainedValue() as String? else { return "" }
        return name
    }

    private static func isDJIBTDevice(_ id: AudioDeviceID) -> Bool {
        let lower = deviceName(id).lowercased()
        let transport = deviceTransport(id)
        return (transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE)
            && (lower.contains("dji mic mini") || lower.contains("djimicmini"))
    }

    private static func deviceTransport(_ id: AudioDeviceID) -> UInt32 {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        _ = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &transport)
        return transport
    }

    private static func findDJIUSBInputDeviceID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return nil }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard !devices.isEmpty,
              AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices) == noErr else { return nil }
        return devices.first { id in
            guard deviceTransport(id) == kAudioDeviceTransportTypeUSB else { return false }
            var manufacturerAddress = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyManufacturer,
                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var manufacturer: Unmanaged<CFString>?
            var manufacturerSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &manufacturerAddress, 0, nil, &manufacturerSize, &manufacturer) == noErr,
                  let name = manufacturer?.takeRetainedValue() as String?,
                  name.lowercased().contains("dji") else { return false }
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
            var streamSize: UInt32 = 0
            return AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr && streamSize > 0
        }
    }

    private static func findBestRealOutputDeviceID() -> AudioDeviceID? {
        var prop = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &prop, 0, nil, &size) == noErr,
              size > 0 else { return nil }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &prop, 0, nil, &size, &devices) == noErr else {
            return nil
        }

        var builtInCandidate: AudioDeviceID?
        var otherCandidate: AudioDeviceID?
        for d in devices {
            var outAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var outSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(d, &outAddr, 0, nil, &outSize) == noErr, outSize > 0 else { continue }

            let name = deviceName(d)
            let lower = name.lowercased()
            if lower.contains("dji mic mini") || lower.contains("djimicmini") || lower.contains("micflow") { continue }

            var tAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyTransportType,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var transport: UInt32 = 0
            var tSize = UInt32(MemoryLayout<UInt32>.size)
            _ = AudioObjectGetPropertyData(d, &tAddr, 0, nil, &tSize, &transport)
            if transport == kAudioDeviceTransportTypeVirtual { continue }

            if transport == kAudioDeviceTransportTypeBuiltIn {
                builtInCandidate = d
            } else if otherCandidate == nil {
                otherCandidate = d
            }
        }
        return builtInCandidate ?? otherCandidate
    }

    private nonisolated static func runAdminShellScript(_ shellCommand: String) -> String? {
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", appleScript]
        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            if proc.terminationStatus == 0 { return nil }
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            let msg = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "exit \(proc.terminationStatus)"
            return msg
        } catch {
            return error.localizedDescription
        }
    }
}
