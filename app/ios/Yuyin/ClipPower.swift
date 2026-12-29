import Foundation

// 只接受完整且通过校验的华为电量回复或通知。字段定义参考 OpenFreebuds/driver/huawei/handler/battery.py。
struct ClipPower {
    struct FrameHeader {
        let service: UInt8
        let command: UInt8
        let payloadLen: Int
    }

    static let linkRequest: Data = {
        let body: [UInt8] = [0x5a,0,11,0,1,1,1,0,2,0,3,0,4,0]
        let crc = checksum(body)
        assert(UInt8(crc >> 8) == 0xF1 && UInt8(truncatingIfNeeded: crc) == 0x3B)
        return Data(body + [UInt8(crc >> 8), UInt8(truncatingIfNeeded: crc)])
    }()

    static let request: Data = {
        let body: [UInt8] = [0x5a,0,9,0,1,8,1,0,2,0,3,0]
        let crc = checksum(body)
        return Data(body + [UInt8(crc >> 8), UInt8(truncatingIfNeeded: crc)])
    }()
    private var pending = Data()
    private(set) var lastFrames = [FrameHeader]()

    mutating func accept(_ data: Data) -> [[String: Int]] {
        pending.append(data)
        var readings = [[String: Int]]()
        lastFrames.removeAll(keepingCapacity: true)
        while let start = pending.firstIndex(of: 0x5a) {
            if start > pending.startIndex || pending.startIndex != 0 {
                pending = Data(pending[start...])
            }
            guard pending.count >= 6 else {
                if pending.count > 512 { pending.removeAll() }
                return readings
            }
            let n = Int(pending[1]) * 256 + Int(pending[2]) + 5
            guard (8...256).contains(n), pending[3] == 0 else {
                pending.removeFirst(); continue
            }
            guard pending.count >= n else {
                if pending.count > 512 { pending.removeAll() }
                return readings
            }
            let packet = Array(pending.prefix(n))
            guard Self.checksum(packet) == 0 else { pending.removeFirst(); continue }
            pending.removeFirst(n)
            lastFrames.append(FrameHeader(service: packet[4], command: packet[5], payloadLen: n - 8))
            if packet[4] == 1, [8, 39].contains(packet[5]), let sample = Self.decode(packet) {
                readings.append(sample)
            }
        }
        pending.removeAll()
        return readings
    }
    static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0
        for byte in bytes {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 { crc = crc & 0x8000 == 0 ? crc << 1 : (crc << 1) ^ 0x1021 }
        }
        return crc
    }
    private static func decode(_ packet: [UInt8]) -> [String:Int]? {
        var values = [String:Int]()
        var i = 6
        let end = packet.count - 2
        while i < end {
            guard i+2 <= end else { return nil }
            let tag = packet[i], count = Int(packet[i+1])
            i += 2
            guard i+count <= end else { return nil }
            if tag == 1, count == 1, packet[i] <= 100 { values["overall"] = Int(packet[i]) }
            if tag == 2, count == 3 {
                for (offset,key) in ["left","right","case"].enumerated() where packet[i+offset] <= 100 {
                    values[key] = Int(packet[i+offset])
                }
            }
            i += count
        }
        return values.isEmpty ? nil : values
    }
}
