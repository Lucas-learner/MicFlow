import Foundation

@main
enum DecoderTest {
    static func main() {
        // Legacy Android capture (jtc268)
        let idle = bytes("55 16 05 2D 19 00 00 01 77 59 02 20 00 01 00 20 00 00 00 00 00 00")
        let press = bytes("55 16 05 2C 19 00 00 01 77 97 02 20 01 01 00 20 00 00 00 00 00 00")

        // Real macOS capture — DJI Mic Mini TX fw 01.01.00.56
        let idleV1 = bytes("55 16 05 04 19 00 00 01 77 e6 00 00 00 05 00 08 00 00 00 00 00 00")
        let pressV1 = bytes("55 16 05 07 19 00 00 01 77 28 00 00 01 05 00 08 00 00 00 00 00 00")

        // Real macOS capture — DJI Mic Mini TX fw 02.03.17.00
        let idleV2 = bytes("55 16 05 01 19 00 00 01 77 94 10 00 00 04 00 08 00 00 00 00 00 00")
        let pressV2 = bytes("55 16 05 08 19 00 00 01 77 5a 10 00 01 04 00 08 00 00 00 00 00 00")

        var decoder = PacketDecoder()
        func feed(_ status: [UInt8], time: Double) -> Int {
            let stream = status.flatMap { statusByte -> [UInt8] in
                var payload = [UInt8](repeating: 0, count: 125)
                payload[6] = 0x55
                payload[10] = 0x10
                payload[11] = statusByte
                return [0xaa, 0x04, 0x00] + payload + [0xa5]
            }
            var count = 0
            for offset in stride(from: 0, to: stream.count, by: 73) {
                count += decoder.receive(Array(stream[offset..<min(offset + 73, stream.count)]), now: time)
            }
            return count
        }

        precondition(feed(idle, time: 1) == 0)
        precondition(feed(press, time: 2) == 1)
        precondition(feed(press, time: 2.1) == 0)
        var corrupt = press
        corrupt[9] ^= 1
        precondition(feed(corrupt, time: 3) == 0)
        precondition(feed(press, time: 4) == 1)

        // Verify fw 01.01.00.56 real capture
        precondition(feed(idleV1, time: 5) == 0)
        precondition(feed(pressV1, time: 6) == 1)

        // Verify fw 02.03.17.00 real capture
        precondition(feed(idleV2, time: 7) == 0)
        precondition(feed(pressV2, time: 8) == 1)

        precondition(decoder.validStatuses == 8)
        print("PASS: partial reads, idle/press across jtc268, fw 01.01.00.56, and fw 02.03.17.00, debounce, invalid checksum")
    }

    private static func bytes(_ hex: String) -> [UInt8] {
        hex.split(separator: " ").map { UInt8($0, radix: 16)! }
    }
}
