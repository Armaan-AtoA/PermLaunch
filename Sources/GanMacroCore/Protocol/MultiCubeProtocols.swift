import Foundation
import CommonCrypto

// MARK: - GAN Gen2/3/4 Packet Validator (from smartcube-web-bluetooth)

public enum GanPacketValidator {
    public static func isValidGen2(_ data: Data) -> Bool {
        guard data.count >= 16 else { return false }
        let msg = GanProtocolMessageView(data)
        let eventType = msg.getBitWord(startBit: 0, bitLength: 4)
        guard [1, 2, 4, 5, 9, 13].contains(eventType) else { return false }
        switch eventType {
        case 1:
            let a = msg.getBitWord(startBit: 4, bitLength: 16)
            let b = msg.getBitWord(startBit: 20, bitLength: 16)
            let c = msg.getBitWord(startBit: 36, bitLength: 16)
            let d = msg.getBitWord(startBit: 52, bitLength: 16)
            return !(a == 0 && b == 0 && c == 0 && d == 0)
        case 2:
            for j in 0..<7 {
                if msg.getBitWord(startBit: 12 + 5 * j, bitLength: 4) > 5 { return false }
            }
            return true
        case 4:
            var cpSum = 0
            for j in 0..<7 { cpSum += msg.getBitWord(startBit: 12 + 3 * j, bitLength: 3) }
            if cpSum > 28 { return false }
            var epSum = 0
            for j in 0..<11 { epSum += msg.getBitWord(startBit: 47 + 4 * j, bitLength: 4) }
            return epSum <= 66
        case 9:
            return msg.getBitWord(startBit: 8, bitLength: 8) <= 100
        case 5:
            for j in 0..<8 {
                let v = msg.getBitWord(startBit: 8 * j + 40, bitLength: 8)
                if v != 0 && (v < 32 || v > 126) { return false }
            }
            return true
        default:
            return true
        }
    }

    public static func isValidGen3(_ data: Data) -> Bool {
        guard data.count >= 16 else { return false }
        let msg = GanProtocolMessageView(data)
        let magic = msg.getBitWord(startBit: 0, bitLength: 8)
        let eventType = msg.getBitWord(startBit: 8, bitLength: 8)
        let dataLength = msg.getBitWord(startBit: 16, bitLength: 8)
        guard magic == 85, dataLength > 0, [1, 2, 6, 7, 16, 17].contains(eventType) else { return false }
        if eventType == 1 {
            let f = msg.getBitWord(startBit: 74, bitLength: 6)
            return [2, 32, 8, 1, 16, 4].contains(f)
        }
        return true
    }

    public static func isValidGen4(_ data: Data) -> Bool {
        guard data.count >= 16 else { return false }
        let msg = GanProtocolMessageView(data)
        let eventType = msg.getBitWord(startBit: 0, bitLength: 8)
        guard [1, 209, 237, 236, 239, 234, 250, 251, 252, 253, 254].contains(eventType) else { return false }
        if eventType == 1 {
            let f = msg.getBitWord(startBit: 66, bitLength: 6)
            return [2, 32, 8, 1, 16, 4].contains(f)
        }
        return true
    }
}

// MARK: - AES-128-ECB Helper

private func aes128ECB(bytes: [UInt8], key: [UInt8], encrypt: Bool) -> [UInt8]? {
    guard key.count == 16, bytes.count % 16 == 0, !bytes.isEmpty else { return nil }
    var out = [UInt8](repeating: 0, count: bytes.count)
    var numBytes = 0
    let op = CCOperation(encrypt ? kCCEncrypt : kCCDecrypt)
    let status = bytes.withUnsafeBytes { inPtr in
        key.withUnsafeBytes { keyPtr in
            CCCrypt(
                op,
                CCAlgorithm(kCCAlgorithmAES),
                CCOptions(kCCOptionECBMode),
                keyPtr.baseAddress,
                kCCKeySizeAES128,
                nil,
                inPtr.baseAddress,
                bytes.count,
                &out,
                out.count,
                &numBytes
            )
        }
    }
    return status == kCCSuccess ? out : nil
}

// MARK: - Giiker Protocol Driver

public final class GiikerProtocolDriver: GanProtocolDriver {
    private static let decryptKey: [Int] = [
        176, 81, 104, 224, 86, 137, 237, 119, 38, 26, 193, 161, 210, 126, 150, 81, 93, 13,
        236, 249, 89, 235, 88, 24, 113, 81, 214, 131, 130, 199, 2, 169, 39, 165, 171, 41
    ]
    private var serial = 0
    private var hasInitialized = false

    public init() {}

    public func createCommandMessage(_ command: GanCubeCommand) -> Data? {
        switch command {
        case .requestBattery: return Data([0xB5])
        case .requestReset: return Data([0xA1])
        default: return nil
        }
    }

    public func handleStateEvent(
        _ eventMessage: Data,
        timestamp: TimeInterval,
        sendRawCommand: (Data) -> Void,
        requestDisconnect: () -> Void
    ) -> [GanCubeEvent] {
        guard eventMessage.count >= 20 else { return [] }
        var raw = [UInt8](eventMessage.prefix(20))
        var logicalBytes = raw.count
        if raw[18] == 0xA7 {
            let k1 = Int((raw[19] >> 4) & 0xF)
            let k2 = Int(raw[19] & 0xF)
            for i in 0..<18 {
                raw[i] = UInt8((Int(raw[i]) + Self.decryptKey[i + k1] + Self.decryptKey[i + k2]) & 0xFF)
            }
            logicalBytes = 18
        }

        var valhex: [Int] = []
        valhex.reserveCapacity(logicalBytes * 2)
        for i in 0..<logicalBytes {
            valhex.append(Int((raw[i] >> 4) & 0xF))
            valhex.append(Int(raw[i] & 0xF))
        }

        if !hasInitialized {
            hasInitialized = true
            return [.facelets(serial: 0)]
        }

        guard valhex.count > 33 else { return [] }
        let faceNibble = valhex[32]
        let dirNibble = valhex[33]
        // Map Giiker face nibble [1:B, 2:D, 3:L, 4:U, 5:R, 6:F] -> URFDLB [0..5]
        let urfdlbByNibble = [-1, 5, 3, 4, 0, 1, 2]
        guard faceNibble >= 1, faceNibble < urfdlbByNibble.count else { return [] }
        let face = urfdlbByNibble[faceNibble]
        let faceLetter = ["U", "R", "F", "D", "L", "B"][face]

        let dirKey = (dirNibble == 9) ? 3 : dirNibble
        if dirKey == 3 {
            // Half-turn ("2") -> emit two quarter turns so macro sequences remain uniform
            serial = (serial + 1) & 0xFF
            let m1 = GanCubeMove(face: face, direction: 0, move: faceLetter, serial: serial, localTimestamp: timestamp, cubeTimestamp: nil)
            serial = (serial + 1) & 0xFF
            let m2 = GanCubeMove(face: face, direction: 0, move: faceLetter, serial: serial, localTimestamp: timestamp, cubeTimestamp: nil)
            return [.move(m1), .move(m2)]
        } else {
            let direction = (dirKey == 4) ? 1 : 0
            let suffix = direction == 1 ? "'" : ""
            serial = (serial + 1) & 0xFF
            return [.move(GanCubeMove(face: face, direction: direction, move: faceLetter + suffix, serial: serial, localTimestamp: timestamp, cubeTimestamp: nil))]
        }
    }
}

// MARK: - GoCube / Rubik's Connected Protocol Driver

public final class GoCubeProtocolDriver: GanProtocolDriver {
    private static let axisPerm = [5, 2, 0, 3, 1, 4]
    private static let oppositeAxis = [3, 4, 5, 0, 1, 2]
    private var lastMoveMeta: (axis: Int, dirBit: Int)?
    private var serial = 0

    public init() {}

    public func createCommandMessage(_ command: GanCubeCommand) -> Data? {
        switch command {
        case .requestBattery: return Data([50])
        case .requestFacelets: return Data([51])
        case .requestReset: return Data([53])
        default: return nil
        }
    }

    public func handleStateEvent(
        _ eventMessage: Data,
        timestamp: TimeInterval,
        sendRawCommand: (Data) -> Void,
        requestDisconnect: () -> Void
    ) -> [GanCubeEvent] {
        let bytes = [UInt8](eventMessage)
        guard bytes.count >= 4,
              bytes[0] == 0x2A,
              bytes[bytes.count - 2] == 0x0D,
              bytes[bytes.count - 1] == 0x0A else { return [] }

        if bytes.count >= 7 {
            var sum = 0
            for i in 0...(bytes.count - 4) { sum += Int(bytes[i]) }
            guard (sum & 0xFF) == Int(bytes[bytes.count - 3]) else { return [] }
        }

        let msgType = bytes[2]
        let msgLen = bytes.count - 6
        var events: [GanCubeEvent] = []

        if msgType == 1 { // Move
            if bytes.count < 8, let last = lastMoveMeta {
                let opp = Self.oppositeAxis[last.axis]
                let dirBit = 1 - last.dirBit
                lastMoveMeta = (opp, dirBit)
                events.append(makeMove(axis: opp, dirBit: dirBit, timestamp: timestamp))
            } else {
                var i = 0
                while i + 1 < msgLen {
                    let b = Int(bytes[3 + i])
                    let axisIdx = b >> 1
                    if axisIdx < Self.axisPerm.count {
                        let axis = Self.axisPerm[axisIdx]
                        let dirBit = b & 1
                        lastMoveMeta = (axis, dirBit)
                        events.append(makeMove(axis: axis, dirBit: dirBit, timestamp: timestamp))
                    }
                    i += 2
                }
            }
        } else if msgType == 2 { // State
            events.append(.facelets(serial: serial))
        } else if msgType == 5, bytes.count > 3 { // Battery
            events.append(.battery(level: min(100, Int(bytes[3]))))
        }

        return events
    }

    private func makeMove(axis: Int, dirBit: Int, timestamp: TimeInterval) -> GanCubeEvent {
        let faceLetter = ["U", "R", "F", "D", "L", "B"][axis]
        let suffix = dirBit == 1 ? "'" : ""
        serial = (serial + 1) & 0xFF
        return .move(GanCubeMove(face: axis, direction: dirBit, move: faceLetter + suffix, serial: serial, localTimestamp: timestamp, cubeTimestamp: nil))
    }
}

// MARK: - QiYi Smart Cube Protocol Driver

public final class QiYiProtocolDriver: GanProtocolDriver {
    private static let key: [UInt8] = [87, 177, 249, 171, 205, 90, 232, 167, 156, 185, 140, 231, 87, 140, 81, 8]
    private static let axisMap = [4, 1, 3, 0, 2, 5]

    private let macBytes: [UInt8]
    private var lastTs: UInt32 = 0
    private var serial = 0

    public init(mac: String) {
        let parts = mac.split(whereSeparator: { $0 == ":" || $0 == "-" || $0 == " " })
        self.macBytes = parts.compactMap { UInt8($0, radix: 16) }
    }

    public func createCommandMessage(_ command: GanCubeCommand) -> Data? {
        guard command == .requestFacelets || command == .requestBattery else { return nil }
        var content: [UInt8] = [0x00, 0x6B, 0x01, 0x00, 0x00, 0x22, 0x06, 0x00, 0x02, 0x08, 0x00]
        for i in stride(from: 5, through: 0, by: -1) {
            content.append(i < macBytes.count ? macBytes[i] : 0)
        }
        return encodeFrame(content)
    }

    public func handleStateEvent(
        _ eventMessage: Data,
        timestamp: TimeInterval,
        sendRawCommand: (Data) -> Void,
        requestDisconnect: () -> Void
    ) -> [GanCubeEvent] {
        let enc = [UInt8](eventMessage)
        guard let dec = aes128ECB(bytes: enc, key: Self.key, encrypt: false), dec.count >= 3 else { return [] }
        if dec[0] == 0xCC && dec[1] == 0x10 { return [] }

        let len = Int(dec[1])
        guard len >= 3, len <= dec.count else { return [] }
        let trimmed = Array(dec[0..<len])
        guard Self.crc16Modbus(trimmed) == 0, trimmed[0] == 0xFE else { return [] }

        let opcode = trimmed[2]
        let ts = Self.readUInt32BE(trimmed, offset: 3)
        var events: [GanCubeEvent] = []

        if opcode == 0x02 { // Hello response
            if trimmed.count >= 7, let ack = encodeFrame(Array(trimmed[2..<7])) {
                sendRawCommand(ack)
            }
            lastTs = ts
            events.append(.facelets(serial: serial))
            if trimmed.count > 35 {
                events.append(.battery(level: min(100, Int(trimmed[35]))))
            }
        } else if opcode == 0x03 { // State change
            if trimmed.count > 91 && trimmed[91] != 0, let ack = encodeFrame(Array(trimmed[2..<7])) {
                sendRawCommand(ack)
            }
            var candidates: [(code: UInt8, ts: UInt32)] = []
            if trimmed.count > 34 {
                candidates.append((trimmed[34], ts))
            }
            for i in 0..<11 {
                let off = 36 + 5 * i
                guard off + 5 <= trimmed.count else { break }
                if trimmed[off..<(off + 5)].allSatisfy({ $0 == 0xFF }) { continue }
                candidates.append((trimmed[off + 4], Self.readUInt32BE(trimmed, offset: off)))
            }
            let newMoves = candidates
                .filter { $0.code >= 1 && $0.code <= 12 && $0.ts > lastTs }
                .sorted { $0.ts < $1.ts }

            for (idx, item) in newMoves.enumerated() {
                let axis = Self.axisMap[Int((item.code - 1) >> 1)]
                let dir = Int(item.code & 1)
                let faceLetter = ["U", "R", "F", "D", "L", "B"][axis]
                let suffix = dir == 1 ? "'" : ""
                serial = (serial + 1) & 0xFF
                events.append(.move(GanCubeMove(
                    face: axis,
                    direction: dir,
                    move: faceLetter + suffix,
                    serial: serial,
                    localTimestamp: idx == newMoves.count - 1 ? timestamp : nil,
                    cubeTimestamp: Int(item.ts)
                )))
            }
            if let last = newMoves.last {
                lastTs = last.ts
            }
            if trimmed.count > 35 {
                events.append(.battery(level: min(100, Int(trimmed[35]))))
            }
        }
        return events
    }

    private func encodeFrame(_ content: [UInt8]) -> Data? {
        var msg: [UInt8] = [0xFE, UInt8(4 + content.count)] + content
        let crc = Self.crc16Modbus(msg)
        msg.append(UInt8(crc & 0xFF))
        msg.append(UInt8((crc >> 8) & 0xFF))
        let pad = (16 - (msg.count % 16)) % 16
        msg.append(contentsOf: repeatElement(0, count: pad))
        guard let enc = aes128ECB(bytes: msg, key: Self.key, encrypt: true) else { return nil }
        return Data(enc)
    }

    private static func readUInt32BE(_ bytes: [UInt8], offset: Int) -> UInt32 {
        guard offset + 3 < bytes.count else { return 0 }
        return (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    private static func crc16Modbus(_ data: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for b in data {
            crc ^= UInt16(b)
            for _ in 0..<8 {
                crc = (crc & 1) != 0 ? ((crc >> 1) ^ 0xA001) : (crc >> 1)
            }
        }
        return crc
    }
}

// MARK: - MoYu 32 Protocol Driver

public final class Moyu32ProtocolDriver: GanProtocolDriver {
    private static let baseKey: [UInt8] = [21, 119, 58, 92, 103, 14, 45, 31, 23, 103, 42, 19, 155, 103, 82, 87]
    private static let baseIV: [UInt8] = [17, 35, 38, 37, 134, 42, 44, 59, 85, 6, 127, 49, 126, 103, 33, 87]

    private let key: [UInt8]
    private let iv: [UInt8]
    private var prevMoveCnt = -1

    public init(mac: String) {
        let parts = mac.split(whereSeparator: { $0 == ":" || $0 == "-" || $0 == " " })
        let macBytes = parts.compactMap { UInt8($0, radix: 16) }
        var k = Self.baseKey
        var v = Self.baseIV
        if macBytes.count == 6 {
            for i in 0..<6 {
                k[i] = UInt8((Int(k[i]) + Int(macBytes[5 - i])) % 255)
                v[i] = UInt8((Int(v[i]) + Int(macBytes[5 - i])) % 255)
            }
        }
        self.key = k
        self.iv = v
    }

    public func createCommandMessage(_ command: GanCubeCommand) -> Data? {
        var req = [UInt8](repeating: 0, count: 20)
        switch command {
        case .requestHardware: req[0] = 161
        case .requestFacelets: req[0] = 163
        case .requestBattery: req[0] = 164
        default: return nil
        }
        return Data(encrypt(req))
    }

    public func handleStateEvent(
        _ eventMessage: Data,
        timestamp: TimeInterval,
        sendRawCommand: (Data) -> Void,
        requestDisconnect: () -> Void
    ) -> [GanCubeEvent] {
        let raw = [UInt8](eventMessage)
        guard raw.count >= 16 else { return [] }
        let dec = decrypt(raw)
        if dec[0] == 171 { return [] } // Gyro packet

        let msg = GanProtocolMessageView(dec)
        let msgType = msg.getBitWord(startBit: 0, bitLength: 8)
        var events: [GanCubeEvent] = []

        if msgType == 163 { // Facelets
            let seq = msg.getBitWord(startBit: 152, bitLength: 8)
            if prevMoveCnt == -1 { prevMoveCnt = seq }
            events.append(.facelets(serial: seq))
        } else if msgType == 164 { // Battery
            let lvl = msg.getBitWord(startBit: 8, bitLength: 8)
            events.append(.battery(level: min(100, lvl)))
        } else if msgType == 165 { // Move
            let seq = msg.getBitWord(startBit: 88, bitLength: 8)
            guard prevMoveCnt != -1, seq != prevMoveCnt else { return [] }
            let rawDelta = (seq - prevMoveCnt) & 0xFF
            let moveDiff = min(rawDelta, 5)
            prevMoveCnt = seq

            // MoYu32 3x3 faces: "FBUDLR" -> map to URFDLB [0..5]
            let moyuToUrfdlb = [2, 5, 0, 3, 4, 1]
            let urfdlbLetters = ["U", "R", "F", "D", "L", "B"]

            for i in stride(from: moveDiff - 1, through: 0, by: -1) {
                let code = msg.getBitWord(startBit: 96 + 5 * i, bitLength: 5)
                let moyuFace = code >> 1
                let dir = code & 1
                guard moyuFace >= 0, moyuFace < moyuToUrfdlb.count else { continue }
                let face = moyuToUrfdlb[moyuFace]
                let suffix = dir == 1 ? "'" : ""
                events.append(.move(GanCubeMove(
                    face: face,
                    direction: dir,
                    move: urfdlbLetters[face] + suffix,
                    serial: (seq - i) & 0xFF,
                    localTimestamp: i == 0 ? timestamp : nil,
                    cubeTimestamp: nil
                )))
            }
        }
        return events
    }

    private func decrypt(_ data: [UInt8]) -> [UInt8] {
        var ret = data
        if ret.count > 16 {
            let off = ret.count - 16
            if let block = aes128ECB(bytes: Array(ret[off..<ret.count]), key: key, encrypt: false) {
                for i in 0..<16 { ret[off + i] = block[i] ^ iv[i] }
            }
        }
        if let block = aes128ECB(bytes: Array(ret[0..<16]), key: key, encrypt: false) {
            for i in 0..<16 { ret[i] = block[i] ^ iv[i] }
        }
        return ret
    }

    private func encrypt(_ data: [UInt8]) -> [UInt8] {
        var ret = data
        for i in 0..<16 { ret[i] ^= iv[i] }
        if let block = aes128ECB(bytes: Array(ret[0..<16]), key: key, encrypt: true) {
            for i in 0..<16 { ret[i] = block[i] }
        }
        if ret.count > 16 {
            let off = ret.count - 16
            for i in 0..<16 { ret[off + i] ^= iv[i] }
            if let block = aes128ECB(bytes: Array(ret[off..<ret.count]), key: key, encrypt: true) {
                for i in 0..<16 { ret[off + i] = block[i] }
            }
        }
        return ret
    }
}
