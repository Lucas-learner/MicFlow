import AppKit
import CoreAudio
import CoreBluetooth
import Foundation
import IOBluetooth

@MainActor
final class BluetoothDiagnostics: NSObject, ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var remainingSeconds = 0
    @Published private(set) var statusMessage = ""
    @Published private(set) var lastOutputDirectory: URL?

    private var centralManager: CBCentralManager?
    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    private var connectedPeripherals: [UUID: CBPeripheral] = [:]
    private var loggedNearbyBLE = Set<UUID>()

    private var startUptime: TimeInterval = 0
    private var targetAddress = ""
    private var targetName = "DJI Mic Mini"
    private var durationSeconds = 15

    private var events: [String] = []
    private var ch12RawData = Data()
    private let maxRawBytes = 1_048_576 // 1 MiB (~37s at 28 KB/s)
    private var ch12BytesIdle = 0
    private var ch12BytesDuringSCO = 0
    private var ch12ChunksDuringSCO: [[UInt8]] = []
    private var lastSCOState = false
    private var idleDuration: TimeInterval = 0
    private var scoDuration: TimeInterval = 0
    private var lastTickUptime: TimeInterval = 0

    private var tickerTask: Task<Void, Never>?
    private var systemEventMonitor: Any?

    func start(address: String, name: String, durationSeconds: Int = 15) {
        guard !isRunning else { return }
        self.targetAddress = address
        self.targetName = name.isEmpty ? "DJI Mic Mini" : name
        self.durationSeconds = max(5, durationSeconds)

        events.removeAll(keepingCapacity: true)
        ch12RawData.removeAll(keepingCapacity: true)
        ch12BytesIdle = 0
        ch12BytesDuringSCO = 0
        ch12ChunksDuringSCO.removeAll()
        discoveredPeripherals.removeAll()
        connectedPeripherals.removeAll()
        loggedNearbyBLE.removeAll()
        idleDuration = 0
        scoDuration = 0

        let now = ProcessInfo.processInfo.systemUptime
        startUptime = now
        lastTickUptime = now
        lastSCOState = Self.isBluetoothAudioRunning(name: self.targetName)

        isRunning = true
        remainingSeconds = self.durationSeconds
        statusMessage = "正在抓包（第 1 步：先对着麦说“测试一二三”，再按配对键进入语音输入并在录音中再按 2 次配对键）"

        log("DIAG_START target=\(self.targetName) addr=\(address) initialSCO=\(lastSCOState)")
        captureSDPAndAudioSnapshot()
        startBLEProbe()
        startSystemMediaKeyMonitor()

        tickerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self, self.isRunning else { return }
                let t = ProcessInfo.processInfo.systemUptime
                let dt = max(0, t - self.lastTickUptime)
                self.lastTickUptime = t

                let sco = Self.isBluetoothAudioRunning(name: self.targetName)
                if sco { self.scoDuration += dt } else { self.idleDuration += dt }
                if sco != self.lastSCOState {
                    self.lastSCOState = sco
                    self.log(sco ? "COREAUDIO_SCO_START" : "COREAUDIO_SCO_STOP")
                }

                let elapsed = t - self.startUptime
                let left = max(0, Int(ceil(Double(self.durationSeconds) - elapsed)))
                if left != self.remainingSeconds {
                    self.remainingSeconds = left
                }
                if elapsed >= Double(self.durationSeconds) {
                    self.stopAndSave()
                    return
                }
            }
        }
    }

    func recordCH12Data(_ bytes: [UInt8], now: TimeInterval) {
        guard isRunning, !bytes.isEmpty else { return }
        if lastSCOState {
            ch12BytesDuringSCO += bytes.count
            if ch12ChunksDuringSCO.count < 8 {
                ch12ChunksDuringSCO.append(Array(bytes.prefix(64)))
            }
            if ch12BytesDuringSCO == bytes.count {
                log("CH12_DATA_DURING_SCO_FIRST_CHUNK len=\(bytes.count) hex=\(Self.hex(bytes.prefix(32)))")
            }
        } else {
            ch12BytesIdle += bytes.count
        }
        if ch12RawData.count < maxRawBytes {
            let take = min(bytes.count, maxRawBytes - ch12RawData.count)
            ch12RawData.append(contentsOf: bytes.prefix(take))
        }
    }

    func recordPressEvent(count: Int) {
        guard isRunning else { return }
        log("DECODER_LINK_PRESS count=\(count) scoActive=\(lastSCOState)")
    }

    func recordChannelLifecycle(_ event: String) {
        guard isRunning else { return }
        log("RFCOMM_CH12_\(event) scoActive=\(lastSCOState)")
    }

    func stopAndSave() {
        guard isRunning else { return }
        isRunning = false
        remainingSeconds = 0
        tickerTask?.cancel()
        tickerTask = nil

        if let systemEventMonitor {
            NSEvent.removeMonitor(systemEventMonitor)
            self.systemEventMonitor = nil
        }

        if let cm = centralManager {
            cm.stopScan()
            for p in connectedPeripherals.values {
                cm.cancelPeripheralConnection(p)
            }
        }
        centralManager = nil
        discoveredPeripherals.removeAll()
        connectedPeripherals.removeAll()
        loggedNearbyBLE.removeAll()

        let elapsed = ProcessInfo.processInfo.systemUptime - startUptime
        log(String(format: "DIAG_END elapsed=%.2fs idle=%.2fs sco=%.2fs ch12IdleBytes=%d ch12SCOBytes=%d",
                   elapsed, idleDuration, scoDuration, ch12BytesIdle, ch12BytesDuringSCO))

        do {
            let dir = try writeReportFiles(elapsed: elapsed)
            lastOutputDirectory = dir
            statusMessage = "诊断完成：已保存到桌面 \(dir.lastPathComponent)"
            NSWorkspace.shared.open(dir)
        } catch {
            statusMessage = "保存诊断日志失败：\(error.localizedDescription)"
        }
    }

    func openLastOutputDirectory() {
        if let dir = lastOutputDirectory {
            NSWorkspace.shared.open(dir)
        }
    }

    private func log(_ line: String) {
        let dt = ProcessInfo.processInfo.systemUptime - startUptime
        let entry = String(format: "[+%06.3fs] %@", max(0, dt), line)
        events.append(entry)
    }

    // MARK: - Part 1: Classic BT SDP & CoreAudio Snapshot (Read-Only, NEVER opens CH 10/11)

    private func captureSDPAndAudioSnapshot() {
        log("--- CLASSIC BLUETOOTH & SDP SNAPSHOT ---")
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        for device in paired {
            let name = device.name ?? ""
            let addr = device.addressString ?? ""
            if addr.caseInsensitiveCompare(targetAddress) == .orderedSame ||
                name.lowercased().contains("dji") {
                log("BT_DEVICE name=\"\(name)\" addr=\(addr) connected=\(device.isConnected()) isHF=\(device.isHandsFreeDevice) isAG=\(device.isHandsFreeAudioGateway) class=0x\(String(device.classOfDevice, radix: 16))")
                let services = device.services as? [IOBluetoothSDPServiceRecord] ?? []
                log("BT_SDP_COUNT count=\(services.count)")
                for (idx, s) in services.enumerated() {
                    var ch: BluetoothRFCOMMChannelID = 0
                    let hasCh = s.getRFCOMMChannelID(&ch) == kIOReturnSuccess
                    var psm: BluetoothL2CAPPSM = 0
                    let hasPsm = s.getL2CAPPSM(&psm) == kIOReturnSuccess
                    let sName = s.getServiceName() ?? "nil"
                    let attrSummary = Self.formatSDPAttributes(s)
                    log("  SDP[\(idx)] name=\"\(sName)\" rfcomm=\(hasCh ? String(ch) : "none") psm=\(hasPsm ? "0x\(String(psm, radix: 16))" : "none") \(attrSummary)")
                }
            }
        }

        log("--- COREAUDIO DJI DEVICES ---")
        for line in Self.dumpCoreAudioDJIDevices() {
            log("  \(line)")
        }
    }

    private static func formatSDPAttributes(_ record: IOBluetoothSDPServiceRecord) -> String {
        guard let attrs = record.attributes as? [NSNumber: IOBluetoothSDPDataElement] else { return "" }
        let keys = attrs.keys.sorted { $0.intValue < $1.intValue }
        var parts: [String] = []
        for key in keys {
            let id = key.uint16Value
            if id == 0x0001 || id == 0x0004 || id == 0x0009 || id == 0x0100 {
                if let el = attrs[key] {
                    let desc = el.description
                        .replacingOccurrences(of: "\n", with: " ")
                        .replacingOccurrences(of: "  +", with: " ", options: .regularExpression)
                    parts.append(String(format: "0x%04x=%@", id, String(desc.prefix(140))))
                }
            }
        }
        return parts.joined(separator: " | ")
    }

    // MARK: - Part 2: BLE GATT Probe

    private func startBLEProbe() {
        centralManager = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: - Part 3: System Media/Shutter Key Monitor

    private func startSystemMediaKeyMonitor() {
        systemEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] event in
            guard event.subtype.rawValue == 8 else { return } // NX_SUBTYPE_AUX_CONTROL_BUTTONS
            let data1 = event.data1
            let keyCode = (data1 & 0xFFFF0000) >> 16
            let keyFlags = data1 & 0x0000FFFF
            let keyState = (keyFlags & 0xFF00) >> 8
            MainActor.assumeIsolated {
                self?.log("SYS_MEDIA_KEY keyCode=\(keyCode) state=0x\(String(keyState, radix: 16)) flags=0x\(String(keyFlags, radix: 16)) scoActive=\(self?.lastSCOState ?? false)")
            }
        }
    }

    // MARK: - Report Generation & CH12 Frame / Codec Analysis

    private func writeReportFiles(elapsed: TimeInterval) throws -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        let dir = desktop.appendingPathComponent("MicFlow-BT-Diag-\(stamp)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let rawURL = dir.appendingPathComponent("ch12_raw.bin")
        try ch12RawData.write(to: rawURL, options: .atomic)

        var lines: [String] = []
        lines.append("=== MicFlow Bluetooth Protocol Diagnostic Report ===")
        lines.append("Timestamp: \(ISO8601DateFormatter().string(from: Date()))")
        lines.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Target: \(targetName) (\(targetAddress))")
        lines.append(String(format: "Duration: %.2fs (idle=%.2fs, scoActive=%.2fs)", elapsed, idleDuration, scoDuration))
        let idleRate = idleDuration > 0.1 ? Double(ch12BytesIdle) / idleDuration : 0
        let scoRate = scoDuration > 0.1 ? Double(ch12BytesDuringSCO) / scoDuration : 0
        lines.append(String(format: "CH12 Idle Bytes: %d (%.1f B/s)", ch12BytesIdle, idleRate))
        lines.append(String(format: "CH12 SCO Bytes:  %d (%.1f B/s)", ch12BytesDuringSCO, scoRate))
        lines.append("CH12 Saved Raw File: ch12_raw.bin (\(ch12RawData.count) bytes)")
        lines.append("")

        if !ch12ChunksDuringSCO.isEmpty {
            lines.append("=== CH12 RAW CHUNKS RECEIVED DURING HFP SCO ===")
            for (i, chunk) in ch12ChunksDuringSCO.enumerated() {
                lines.append("  chunk[\(i)] (\(chunk.count)B): \(Self.hex(chunk[...]))")
            }
            lines.append("")
        }

        lines.append("=== CH12 FRAME & AUDIO PAYLOAD ANALYSIS ===")
        lines.append(contentsOf: analyzeCH12Raw(ch12RawData))
        lines.append("")

        lines.append("=== EVENT TIMELINE (SDP / CoreAudio / BLE GATT / Media Keys / Link Presses) ===")
        lines.append(contentsOf: events)
        lines.append("")

        let reportURL = dir.appendingPathComponent("report.txt")
        try lines.joined(separator: "\n").write(to: reportURL, atomically: true, encoding: .utf8)
        return dir
    }

    private func analyzeCH12Raw(_ data: Data) -> [String] {
        guard !data.isEmpty else { return ["(No CH12 bytes captured)"] }
        let b = [UInt8](data)
        var out: [String] = []

        var i = 0
        var totalFrames = 0
        var audioCountHist: [Int: Int] = [:]
        var extraLenHist: [Int: Int] = [:]
        var uniqueExtras: [String] = []
        var packets: [[UInt8]] = []
        var statusStream: [UInt8] = []
        var uniqueStatuses: [String] = []
        var lastStatusHex = ""

        while i < b.count {
            if b[i] != 0xaa { i += 1; continue }
            guard i + 3 < b.count else { break }
            let header = (Int(b[i + 1]) << 8) | Int(b[i + 2])
            let audioCount = (header >> 10) & 15
            let extra = header & 1023
            let end = i + 3 + audioCount * 125 + extra
            guard header >> 14 == 0, audioCount <= 8, end < b.count, b[end] == 0xa5 else {
                i += 1
                continue
            }

            totalFrames += 1
            audioCountHist[audioCount, default: 0] += 1
            extraLenHist[extra, default: 0] += 1

            if extra > 0 && uniqueExtras.count < 12 {
                let extraSlice = b[(i + 3 + audioCount * 125)..<end]
                let h = Self.hex(extraSlice.prefix(48))
                if !uniqueExtras.contains(h) { uniqueExtras.append(h) }
            }

            for a in 0..<audioCount {
                let off = i + 3 + a * 125
                let pkt = Array(b[off..<(off + 125)])
                if packets.count < 600 {
                    packets.append(pkt)
                }
                if pkt[6] == 0x55 && pkt[10] == 0x10 {
                    statusStream.append(pkt[11])
                    while let sIdx = statusStream.firstIndex(of: 0x55) {
                        statusStream.removeFirst(sIdx)
                        guard statusStream.count >= 22 else { break }
                        if statusStream[1] & 0x7f == 0x16 && statusStream[7] == 1 && statusStream[8] == 0x77 {
                            let h = Self.hex(statusStream[0..<22])
                            if h != lastStatusHex && uniqueStatuses.count < 30 {
                                uniqueStatuses.append(h)
                                lastStatusHex = h
                            }
                            statusStream.removeFirst(22)
                        } else {
                            statusStream.removeFirst()
                        }
                    }
                }
            }
            i = end + 1
        }

        out.append("Parsed AA...A5 frames: \(totalFrames)")
        out.append("audioCount histogram: \(audioCountHist.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ", "))")
        out.append("extraLen histogram:   \(extraLenHist.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ", "))")
        if !uniqueExtras.isEmpty {
            out.append("Sample extra payloads:")
            for (idx, ex) in uniqueExtras.enumerated() {
                out.append("  extra[\(idx)]: \(ex)")
            }
        }
        if !uniqueStatuses.isEmpty {
            out.append("Distinct 22-byte 55 16 status packets (\(uniqueStatuses.count)):")
            for (idx, st) in uniqueStatuses.enumerated() {
                out.append("  status[\(idx)]: \(st)")
            }
        }

        guard !packets.isEmpty else { return out }
        out.append("Total 125-byte packets sampled for analysis: \(packets.count)")

        // Byte-offset variability across sampled 125-byte packets
        var constantOffsets: [String] = []
        var lowCardinalityOffsets: [String] = []
        var payloadByteCounts = [Int](repeating: 0, count: 256)
        var payloadTotal = 0

        for pos in 0..<125 {
            var set = Set<UInt8>()
            for p in packets { set.insert(p[pos]) }
            if set.count == 1, let only = set.first {
                constantOffsets.append(String(format: "[%d]=%02x", pos, only))
            } else if set.count <= 8 {
                let vals = set.sorted().map { String(format: "%02x", $0) }.joined(separator: "/")
                lowCardinalityOffsets.append("[\(pos)]={\(vals)}")
            }
            if pos >= 12 {
                for p in packets {
                    payloadByteCounts[Int(p[pos])] += 1
                    payloadTotal += 1
                }
            }
        }

        var entropy = 0.0
        if payloadTotal > 0 {
            for c in payloadByteCounts where c > 0 {
                let p = Double(c) / Double(payloadTotal)
                entropy -= p * log2(p)
            }
        }

        out.append("Constant byte offsets (same across all \(packets.count) pkts): \(constantOffsets.joined(separator: " "))")
        out.append("Low-cardinality offsets (<=8 vals): \(lowCardinalityOffsets.joined(separator: " "))")
        out.append(String(format: "Byte entropy [12..124]: %.3f bits/byte (max 8.0; compressed/encrypted ~7.5-8.0)", entropy))

        // Check common codec sync markers at offsets 0..24
        var syncHits: [String] = []
        for pos in 0..<24 {
            let c9c = packets.filter { $0[pos] == 0x9c }.count
            let cad = packets.filter { $0[pos] == 0xad }.count
            if c9c > packets.count / 2 { syncHits.append("offset[\(pos)]=0x9c (SBC sync) \(c9c)/\(packets.count)") }
            if cad > packets.count / 2 { syncHits.append("offset[\(pos)]=0xad (mSBC sync) \(cad)/\(packets.count)") }
        }
        out.append("Codec sync marker scan: \(syncHits.isEmpty ? "none at fixed offset 0..23" : syncHits.joined(separator: ", "))")

        // Dump 6 early packets + 6 mid packets (full 125 bytes)
        let sampleIndices: [Int] = Array(0..<min(6, packets.count)) +
            (packets.count > 200 ? Array(200..<min(206, packets.count)) : [])
        out.append("Full 125-byte packet dumps (\(sampleIndices.count) samples):")
        for idx in sampleIndices {
            let p = packets[idx]
            out.append("  pkt[\(idx)]:")
            out.append("    000..031: \(Self.hex(p[0..<32]))")
            out.append("    032..063: \(Self.hex(p[32..<64]))")
            out.append("    064..095: \(Self.hex(p[64..<96]))")
            out.append("    096..124: \(Self.hex(p[96..<125]))")
        }

        return out
    }

    // MARK: - CoreAudio Helpers

    private static func dumpCoreAudioDJIDevices() -> [String] {
        var result: [String] = []
        var prop = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &prop, 0, nil, &size) == noErr,
              size > 0 else { return result }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &prop, 0, nil, &size, &devices) == noErr else {
            return result
        }

        for d in devices {
            var nameAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceNameCFString,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var cfName: Unmanaged<CFString>?
            var nSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(d, &nameAddr, 0, nil, &nSize, &cfName) == noErr,
                  let devName = cfName?.takeRetainedValue() as String?,
                  devName.lowercased().contains("dji") else { continue }

            var rate: Float64 = 0
            var rSize = UInt32(MemoryLayout<Float64>.size)
            var rateAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyNominalSampleRate,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyData(d, &rateAddr, 0, nil, &rSize, &rate)

            var running: UInt32 = 0
            var runSize = UInt32(MemoryLayout<UInt32>.size)
            var runAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyData(d, &runAddr, 0, nil, &runSize, &running)

            var inSize: UInt32 = 0
            var inAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyDataSize(d, &inAddr, 0, nil, &inSize)

            var outSize: UInt32 = 0
            var outAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyDataSize(d, &outAddr, 0, nil, &outSize)

            // Available sample rates
            var availAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyAvailableNominalSampleRates,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var availSize: UInt32 = 0
            var ratesDesc = ""
            if AudioObjectGetPropertyDataSize(d, &availAddr, 0, nil, &availSize) == noErr, availSize > 0 {
                var ranges = [AudioValueRange](repeating: AudioValueRange(), count: Int(availSize) / MemoryLayout<AudioValueRange>.size)
                if AudioObjectGetPropertyData(d, &availAddr, 0, nil, &availSize, &ranges) == noErr {
                    ratesDesc = ranges.map { "\(Int($0.mMinimum))..\(Int($0.mMaximum))" }.joined(separator: ",")
                }
            }

            result.append("id=\(d) name=\"\(devName)\" rate=\(Int(rate)) availRates=[\(ratesDesc)] running=\(running) inStreams=\(Int(inSize)/MemoryLayout<AudioStreamID>.size) outStreams=\(Int(outSize)/MemoryLayout<AudioStreamID>.size)")
        }
        return result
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

    private static func hex(_ slice: ArraySlice<UInt8>) -> String {
        slice.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    private static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    private static func propsString(_ p: CBCharacteristicProperties) -> String {
        var s: [String] = []
        if p.contains(.read) { s.append("R") }
        if p.contains(.write) { s.append("W") }
        if p.contains(.writeWithoutResponse) { s.append("WNR") }
        if p.contains(.notify) { s.append("N") }
        if p.contains(.indicate) { s.append("I") }
        return s.joined(separator: ",")
    }
}

// MARK: - CoreBluetooth Delegates

extension BluetoothDiagnostics: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            guard self.isRunning else { return }
            self.log("BLE_STATE state=\(central.state.rawValue)")
            guard central.state == .poweredOn else { return }

            let probeUUIDs = ["FFF0", "1800", "180A", "180F", "1812", "184E", "1853", "FEAA", "FFE0", "FD5F"]
                .map { CBUUID(string: $0) }
            let connected = central.retrieveConnectedPeripherals(withServices: probeUUIDs)
            self.log("BLE_ALREADY_CONNECTED count=\(connected.count)")
            for p in connected {
                let pName = p.name ?? "nil"
                self.log("  BLE_CONN name=\"\(pName)\" id=\(p.identifier.uuidString)")
                if pName.lowercased().contains("dji") || pName.lowercased().contains("mic") {
                    self.connectBLE(p, via: central)
                }
            }
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            self.log("BLE_SCAN_STARTED")
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any],
                                    rssi RSSI: NSNumber) {
        let advName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        let mfgData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let svcUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map(\.uuidString) ?? []

        MainActor.assumeIsolated {
            guard self.isRunning else { return }
            let name = peripheral.name ?? advName
            let lower = name.lowercased()
            let mfgHex = mfgData.map { Self.hex($0) } ?? ""
            let isDJI = lower.contains("dji") || lower.contains("mic") ||
                mfgHex.hasPrefix("aa 08") || mfgHex.hasPrefix("a3 2c") ||
                mfgHex.hasPrefix("e0 03") || svcUUIDs.contains("FFF0")

            if isDJI {
                self.log("BLE_FOUND_DJI name=\"\(name)\" id=\(peripheral.identifier.uuidString) rssi=\(RSSI) svcs=[\(svcUUIDs.joined(separator: ","))] mfg=[\(mfgHex)] scoActive=\(self.lastSCOState)")
                self.connectBLE(peripheral, via: central)
            } else if RSSI.intValue >= -65 && self.loggedNearbyBLE.count < 15 && !self.loggedNearbyBLE.contains(peripheral.identifier) {
                self.loggedNearbyBLE.insert(peripheral.identifier)
                self.log("BLE_NEARBY name=\"\(name)\" id=\(peripheral.identifier.uuidString) rssi=\(RSSI) svcs=[\(svcUUIDs.joined(separator: ","))] mfg=[\(mfgHex)]")
            }
        }
    }

    private func connectBLE(_ peripheral: CBPeripheral, via central: CBCentralManager) {
        guard discoveredPeripherals[peripheral.identifier] == nil else { return }
        discoveredPeripherals[peripheral.identifier] = peripheral
        peripheral.delegate = self
        central.connect(peripheral, options: nil)
        log("BLE_CONNECTING id=\(peripheral.identifier.uuidString)")
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            guard self.isRunning else { return }
            self.connectedPeripherals[peripheral.identifier] = peripheral
            self.log("BLE_CONNECTED name=\"\(peripheral.name ?? "nil")\" id=\(peripheral.identifier.uuidString) scoActive=\(self.lastSCOState)")
            peripheral.discoverServices(nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            guard self.isRunning else { return }
            self.log("BLE_CONNECT_FAIL id=\(peripheral.identifier.uuidString) err=\(error?.localizedDescription ?? "nil")")
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            guard self.isRunning else { return }
            self.connectedPeripherals.removeValue(forKey: peripheral.identifier)
            self.log("BLE_DISCONNECTED id=\(peripheral.identifier.uuidString) err=\(error?.localizedDescription ?? "nil") scoActive=\(self.lastSCOState)")
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard self.isRunning else { return }
            if let error {
                self.log("BLE_SERVICES_ERR err=\(error.localizedDescription)")
                return
            }
            let services = peripheral.services ?? []
            self.log("BLE_SERVICES count=\(services.count)")
            for s in services {
                self.log("  BLE_SVC uuid=\(s.uuid.uuidString)")
                peripheral.discoverCharacteristics(nil, for: s)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard self.isRunning else { return }
            if let error {
                self.log("BLE_CHARS_ERR svc=\(service.uuid.uuidString) err=\(error.localizedDescription)")
                return
            }
            for c in service.characteristics ?? [] {
                self.log("    BLE_CHAR svc=\(service.uuid.uuidString) char=\(c.uuid.uuidString) props=[\(Self.propsString(c.properties))]")
                if c.properties.contains(.read) {
                    peripheral.readValue(for: c)
                }
                if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                    peripheral.setNotifyValue(true, for: c)
                }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let data = characteristic.value
        let uuid = characteristic.uuid.uuidString
        let errDesc = error?.localizedDescription
        MainActor.assumeIsolated {
            guard self.isRunning else { return }
            if let errDesc {
                self.log("BLE_VAL_ERR char=\(uuid) err=\(errDesc)")
                return
            }
            let hexStr = data.map { Self.hex($0) } ?? ""
            self.log("BLE_VALUE char=\(uuid) len=\(data?.count ?? 0) scoActive=\(self.lastSCOState) hex=\(hexStr)")
        }
    }
}
