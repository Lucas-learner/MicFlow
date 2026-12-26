import Foundation

struct PacketDecoder {
    private var stream: [UInt8] = []
    private var status: [UInt8] = []
    private var lastPress: TimeInterval?
    private var wasPressed = false
    private(set) var validStatuses = 0

    mutating func receive(_ bytes: [UInt8], now: TimeInterval) -> Int {
        receive(bytes, now: now, onAudioFrame: nil)
    }

    mutating func receive(
        _ bytes: [UInt8],
        now: TimeInterval,
        onAudioFrame: ((ArraySlice<UInt8>, UInt8) -> Void)?
    ) -> Int {
        stream.append(contentsOf: bytes)
        var presses = 0
        while let start = stream.firstIndex(of: 0xaa) {
            stream.removeFirst(start)
            guard stream.count >= 4 else { return presses }
            let header = Int(stream[1]) << 8 | Int(stream[2])
            let audioCount = (header >> 10) & 15
            guard header >> 14 == 0, audioCount <= 8 else {
                stream.removeFirst()
                continue
            }
            let end = 3 + audioCount * 125 + (header & 1023)
            guard stream.count > end else { return presses }
            guard stream[end] == 0xa5 else {
                stream.removeFirst()
                continue
            }
            for index in 0..<audioCount {
                let offset = 3 + index * 125
                if stream[offset + 6] == 0x55 && stream[offset + 10] == 0x10 {
                    if receiveStatusByte(stream[offset + 11], now: now) { presses += 1 }
                } else {
                    status.removeAll()
                }
                if let onAudioFrame {
                    onAudioFrame(stream[(offset + 13)..<(offset + 124)], stream[offset + 12])
                }
            }
            stream.removeFirst(end + 1)
        }
        stream.removeAll()
        return presses
    }

    private mutating func receiveStatusByte(_ byte: UInt8, now: TimeInterval) -> Bool {
        status.append(byte)
        while let start = status.firstIndex(of: 0x55) {
            status.removeFirst(start)
            guard status.count >= 22 else { return false }
            guard status[1] & 0x7f == 0x16, status[7] == 1, status[8] == 0x77,
                  status[9] == Self.checksum(status[10..<22]) else {
                status.removeFirst()
                continue
            }
            let pressed = status[12] == 1
            status.removeFirst(22)
            validStatuses += 1
            // Count a press on the rising edge of the button state (released -> pressed)
            // rather than on the level. One physical press is counted exactly once even when
            // the pressed state is reported across several consecutive frames, while rapid
            // multi-clicks still register because each press is a fresh rising edge. A short
            // refractory filters contact bounce. The previous 0.5s level-debounce swallowed
            // genuine double-clicks and made a quick second press feel "missed".
            let risingEdge = pressed && !wasPressed
            wasPressed = pressed
            guard risingEdge, lastPress.map({ now - $0 >= 0.05 }) ?? true else { return false }
            lastPress = now
            return true
        }
        status.removeAll()
        return false
    }

    private static func checksum(_ bytes: ArraySlice<UInt8>) -> UInt8 {
        var crc: UInt8 = 0x77
        for byte in bytes {
            crc ^= byte
            for _ in 0..<8 {
                crc = crc & 1 == 1 ? (crc >> 1) ^ 0x8c : crc >> 1
            }
        }
        return crc
    }
}
