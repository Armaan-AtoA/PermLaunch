import Foundation

public protocol GanProtocolDriver: AnyObject {
    func createCommandMessage(_ command: GanCubeCommand) -> Data?
    func handleStateEvent(
        _ eventMessage: Data,
        timestamp: TimeInterval,
        sendRawCommand: (Data) -> Void,
        requestDisconnect: () -> Void
    ) -> [GanCubeEvent]
}

private let ganFaces = ["U", "R", "F", "D", "L", "B"]

private func formatMove(face: Int, direction: Int) -> String? {
    guard face >= 0, face < ganFaces.count else { return nil }
    let suffix = (direction == 1) ? "'" : ""
    return ganFaces[face] + suffix
}

/// Driver implementation for GAN Gen2 protocol:
/// GAN 356 i Carry, GAN 356 i Carry E, GAN 356 i Carry S, GAN 356 i 3, GAN12 ui, Monster Go 3Ai.
public final class GanGen2ProtocolDriver: GanProtocolDriver {
    private var lastSerial: Int = -1
    private var lastMoveTimestamp: TimeInterval = 0
    private var cubeTimestamp: Int = 0

    public init() {}

    public func createCommandMessage(_ command: GanCubeCommand) -> Data? {
        var msg = [UInt8](repeating: 0, count: 20)
        switch command {
        case .requestFacelets:
            msg[0] = 0x04
        case .requestHardware:
            msg[0] = 0x05
        case .requestBattery:
            msg[0] = 0x09
        case .requestReset:
            let resetBytes: [UInt8] = [0x0A, 0x05, 0x39, 0x77, 0x00, 0x00, 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB]
            for (idx, b) in resetBytes.enumerated() {
                msg[idx] = b
            }
        }
        return Data(msg)
    }

    public func handleStateEvent(
        _ eventMessage: Data,
        timestamp: TimeInterval,
        sendRawCommand: (Data) -> Void,
        requestDisconnect: () -> Void
    ) -> [GanCubeEvent] {
        var events: [GanCubeEvent] = []
        let msg = GanProtocolMessageView(eventMessage)
        let eventType = msg.getBitWord(startBit: 0, bitLength: 4)

        switch eventType {
        case 0x02: // MOVE
            if lastSerial != -1 {
                let serial = msg.getBitWord(startBit: 4, bitLength: 8)
                let diff = min((serial - lastSerial) & 0xFF, 7)
                lastSerial = serial

                if diff > 0 {
                    for i in stride(from: diff - 1, through: 0, by: -1) {
                        let face = msg.getBitWord(startBit: 12 + 5 * i, bitLength: 4)
                        let direction = msg.getBitWord(startBit: 16 + 5 * i, bitLength: 1)
                        var elapsed = msg.getBitWord(startBit: 47 + 16 * i, bitLength: 16)
                        if elapsed == 0 {
                            elapsed = Int((timestamp - lastMoveTimestamp) * 1000.0)
                        }
                        cubeTimestamp += elapsed
                        if let moveStr = formatMove(face: face, direction: direction) {
                            events.append(.move(GanCubeMove(
                                face: face,
                                direction: direction,
                                move: moveStr,
                                serial: (serial - i) & 0xFF,
                                localTimestamp: i == 0 ? timestamp : nil,
                                cubeTimestamp: cubeTimestamp
                            )))
                        }
                    }
                    lastMoveTimestamp = timestamp
                }
            }

        case 0x04: // FACELETS
            let serial = msg.getBitWord(startBit: 4, bitLength: 8)
            if lastSerial == -1 {
                lastSerial = serial
            }
            events.append(.facelets(serial: serial))

        case 0x05: // HARDWARE
            let hwMajor = msg.getBitWord(startBit: 8, bitLength: 8)
            let hwMinor = msg.getBitWord(startBit: 16, bitLength: 8)
            let swMajor = msg.getBitWord(startBit: 24, bitLength: 8)
            let swMinor = msg.getBitWord(startBit: 32, bitLength: 8)
            let gyroSupported = msg.getBitWord(startBit: 104, bitLength: 1) != 0

            var nameChars: [UInt8] = []
            for i in 0..<8 {
                let byte = UInt8(msg.getBitWord(startBit: i * 8 + 40, bitLength: 8))
                if byte != 0 {
                    nameChars.append(byte)
                }
            }
            let hardwareName = String(bytes: nameChars, encoding: .utf8) ?? "GAN Cube"
            events.append(.hardware(
                name: hardwareName,
                hardwareVersion: "\(hwMajor).\(hwMinor)",
                softwareVersion: "\(swMajor).\(swMinor)",
                gyroSupported: gyroSupported
            ))

        case 0x09: // BATTERY
            let batteryLevel = msg.getBitWord(startBit: 8, bitLength: 8)
            events.append(.battery(level: min(batteryLevel, 100)))

        case 0x0D: // DISCONNECT
            requestDisconnect()
            events.append(.disconnect)

        default:
            break
        }

        return events
    }
}

/// Shared FIFO recovery logic for Gen3 and Gen4 protocols
private protocol GanBufferedMoveDriver: AnyObject {
    var serial: Int { get set }
    var lastSerial: Int { get set }
    var lastLocalTimestamp: TimeInterval? { get set }
    var moveBuffer: [GanCubeMove] { get set }
    func buildHistoryRequest(serial: Int, count: Int) -> Data
}

private extension GanBufferedMoveDriver {
    func requestMoveHistory(serial: Int, count: Int, sendRawCommand: (Data) -> Void) {
        var adjSerial = serial
        var adjCount = count
        if adjSerial % 2 == 0 {
            adjSerial = (adjSerial - 1) & 0xFF
        }
        if adjCount % 2 == 1 {
            adjCount += 1
        }
        adjCount = min(adjCount, adjSerial + 1)
        sendRawCommand(buildHistoryRequest(serial: adjSerial, count: adjCount))
    }

    func evictMoveBuffer(sendRawCommand: ((Data) -> Void), requestDisconnect: (() -> Void)) -> [GanCubeEvent] {
        var evicted: [GanCubeEvent] = []
        while !moveBuffer.isEmpty {
            let head = moveBuffer[0]
            let diff = lastSerial == -1 ? 1 : (head.serial - lastSerial) & 0xFF
            if diff > 1 {
                requestMoveHistory(serial: head.serial, count: diff, sendRawCommand: sendRawCommand)
                break
            } else {
                moveBuffer.removeFirst()
                evicted.append(.move(head))
                lastSerial = head.serial
            }
        }
        if moveBuffer.count > 16 {
            requestDisconnect()
        }
        return evicted
    }

    func evictMoveBufferWithoutRecovery() -> [GanCubeEvent] {
        var evicted: [GanCubeEvent] = []
        while !moveBuffer.isEmpty {
            let head = moveBuffer[0]
            let diff = lastSerial == -1 ? 1 : (head.serial - lastSerial) & 0xFF
            if diff > 1 {
                break
            } else {
                moveBuffer.removeFirst()
                evicted.append(.move(head))
                lastSerial = head.serial
            }
        }
        return evicted
    }

    func isSerialInRange(start: Int, end: Int, serial: Int, closedStart: Bool = false, closedEnd: Bool = false) -> Bool {
        ((end - start) & 0xFF) >= ((serial - start) & 0xFF)
            && (closedStart || ((start - serial) & 0xFF) > 0)
            && (closedEnd || ((end - serial) & 0xFF) > 0)
    }

    func injectMissedMoveToBuffer(_ move: GanCubeMove) {
        if let head = moveBuffer.first {
            if moveBuffer.contains(where: { $0.serial == move.serial }) { return }
            if !isSerialInRange(start: lastSerial, end: head.serial, serial: move.serial) { return }
            if move.serial == ((head.serial - 1) & 0xFF) {
                moveBuffer.insert(move, at: 0)
            }
        } else {
            if isSerialInRange(start: lastSerial, end: serial, serial: move.serial, closedStart: false, closedEnd: true) {
                moveBuffer.insert(move, at: 0)
            }
        }
    }

    func checkIfMoveMissed(sendRawCommand: (Data) -> Void) {
        let diff = (serial - lastSerial) & 0xFF
        if diff > 0, serial != 0 {
            let startSerial = moveBuffer.first?.serial ?? ((serial + 1) & 0xFF)
            requestMoveHistory(serial: startSerial, count: diff + 1, sendRawCommand: sendRawCommand)
        }
    }
}

/// Driver implementation for GAN Gen3 protocol (e.g. GAN 356 i Carry 2).
public final class GanGen3ProtocolDriver: GanProtocolDriver, GanBufferedMoveDriver {
    var serial: Int = -1
    var lastSerial: Int = -1
    var lastLocalTimestamp: TimeInterval?
    var moveBuffer: [GanCubeMove] = []

    public init() {}

    public func createCommandMessage(_ command: GanCubeCommand) -> Data? {
        var msg = [UInt8](repeating: 0, count: 16)
        switch command {
        case .requestFacelets:
            msg[0] = 0x68; msg[1] = 0x01
        case .requestHardware:
            msg[0] = 0x68; msg[1] = 0x04
        case .requestBattery:
            msg[0] = 0x68; msg[1] = 0x07
        case .requestReset:
            let bytes: [UInt8] = [0x68, 0x05, 0x05, 0x39, 0x77, 0x00, 0x00, 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB]
            for (idx, b) in bytes.enumerated() { msg[idx] = b }
        }
        return Data(msg)
    }

    func buildHistoryRequest(serial: Int, count: Int) -> Data {
        var msg = [UInt8](repeating: 0, count: 16)
        msg[0] = 0x68
        msg[1] = 0x03
        msg[2] = UInt8(serial & 0xFF)
        msg[3] = 0
        msg[4] = UInt8(count & 0xFF)
        msg[5] = 0
        return Data(msg)
    }

    public func handleStateEvent(
        _ eventMessage: Data,
        timestamp: TimeInterval,
        sendRawCommand: (Data) -> Void,
        requestDisconnect: () -> Void
    ) -> [GanCubeEvent] {
        var events: [GanCubeEvent] = []
        let msg = GanProtocolMessageView(eventMessage)
        let magic = msg.getBitWord(startBit: 0, bitLength: 8)
        let eventType = msg.getBitWord(startBit: 8, bitLength: 8)
        let dataLength = msg.getBitWord(startBit: 16, bitLength: 8)

        guard magic == 0x55, dataLength > 0 else { return events }

        switch eventType {
        case 0x01: // MOVE
            if lastSerial != -1 {
                lastLocalTimestamp = timestamp
                let cubeTs = msg.getBitWord(startBit: 24, bitLength: 32, littleEndian: true)
                let moveSerial = msg.getBitWord(startBit: 56, bitLength: 16, littleEndian: true)
                serial = moveSerial

                let direction = msg.getBitWord(startBit: 72, bitLength: 2)
                let faceCode = msg.getBitWord(startBit: 74, bitLength: 6)
                let face = [2, 32, 8, 1, 16, 4].firstIndex(of: faceCode) ?? -1

                if let moveStr = formatMove(face: face, direction: direction) {
                    moveBuffer.append(GanCubeMove(
                        face: face,
                        direction: direction,
                        move: moveStr,
                        serial: moveSerial,
                        localTimestamp: timestamp,
                        cubeTimestamp: cubeTs
                    ))
                }
                events = evictMoveBuffer(sendRawCommand: sendRawCommand, requestDisconnect: requestDisconnect)
            }

        case 0x06: // MOVE_HISTORY
            let startSerial = msg.getBitWord(startBit: 24, bitLength: 8)
            let count = max(0, (dataLength - 1) * 2)
            for i in 0..<count {
                let faceCode = msg.getBitWord(startBit: 32 + 4 * i, bitLength: 3)
                let face = [1, 5, 3, 0, 4, 2].firstIndex(of: faceCode) ?? -1
                let direction = msg.getBitWord(startBit: 35 + 4 * i, bitLength: 1)
                if let moveStr = formatMove(face: face, direction: direction) {
                    injectMissedMoveToBuffer(GanCubeMove(
                        face: face,
                        direction: direction,
                        move: moveStr,
                        serial: (startSerial - i) & 0xFF,
                        localTimestamp: nil,
                        cubeTimestamp: nil
                    ))
                }
            }
            events = evictMoveBufferWithoutRecovery()

        case 0x02: // FACELETS
            let faceSerial = msg.getBitWord(startBit: 24, bitLength: 16, littleEndian: true)
            serial = faceSerial
            if lastSerial != -1, let lastTs = lastLocalTimestamp, (timestamp - lastTs) > 0.5 {
                checkIfMoveMissed(sendRawCommand: sendRawCommand)
            }
            if lastSerial == -1 {
                lastSerial = faceSerial
            }
            events.append(.facelets(serial: faceSerial))

        case 0x07: // HARDWARE
            let swMajor = msg.getBitWord(startBit: 72, bitLength: 4)
            let swMinor = msg.getBitWord(startBit: 76, bitLength: 4)
            let hwMajor = msg.getBitWord(startBit: 80, bitLength: 4)
            let hwMinor = msg.getBitWord(startBit: 84, bitLength: 4)
            var nameChars: [UInt8] = []
            for i in 0..<5 {
                let byte = UInt8(msg.getBitWord(startBit: i * 8 + 32, bitLength: 8))
                if byte != 0 { nameChars.append(byte) }
            }
            let hardwareName = String(bytes: nameChars, encoding: .utf8) ?? "GAN Cube"
            events.append(.hardware(
                name: hardwareName,
                hardwareVersion: "\(hwMajor).\(hwMinor)",
                softwareVersion: "\(swMajor).\(swMinor)",
                gyroSupported: false
            ))

        case 0x10: // BATTERY
            let batteryLevel = msg.getBitWord(startBit: 24, bitLength: 8)
            events.append(.battery(level: min(batteryLevel, 100)))

        case 0x11: // DISCONNECT
            requestDisconnect()
            events.append(.disconnect)

        default:
            break
        }

        return events
    }
}

/// Driver implementation for GAN Gen4 protocol (GAN12 ui Maglev / GAN14 ui FreePlay).
public final class GanGen4ProtocolDriver: GanProtocolDriver, GanBufferedMoveDriver {
    var serial: Int = -1
    var lastSerial: Int = -1
    var lastLocalTimestamp: TimeInterval?
    var moveBuffer: [GanCubeMove] = []
    private var hwInfo: [Int: String] = [:]

    public init() {}

    public func createCommandMessage(_ command: GanCubeCommand) -> Data? {
        var msg = [UInt8](repeating: 0, count: 20)
        switch command {
        case .requestFacelets:
            let b: [UInt8] = [0xDD, 0x04, 0x00, 0xED, 0x00, 0x00]
            for (i, v) in b.enumerated() { msg[i] = v }
        case .requestHardware:
            hwInfo = [:]
            let b: [UInt8] = [0xDF, 0x03, 0x00, 0x00, 0x00]
            for (i, v) in b.enumerated() { msg[i] = v }
        case .requestBattery:
            let b: [UInt8] = [0xDD, 0x04, 0x00, 0xEF, 0x00, 0x00]
            for (i, v) in b.enumerated() { msg[i] = v }
        case .requestReset:
            let b: [UInt8] = [0xD2, 0x0D, 0x05, 0x39, 0x77, 0x00, 0x00, 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB]
            for (i, v) in b.enumerated() { msg[i] = v }
        }
        return Data(msg)
    }

    func buildHistoryRequest(serial: Int, count: Int) -> Data {
        var msg = [UInt8](repeating: 0, count: 20)
        msg[0] = 0xD1
        msg[1] = 0x04
        msg[2] = UInt8(serial & 0xFF)
        msg[3] = 0
        msg[4] = UInt8(count & 0xFF)
        msg[5] = 0
        return Data(msg)
    }

    public func handleStateEvent(
        _ eventMessage: Data,
        timestamp: TimeInterval,
        sendRawCommand: (Data) -> Void,
        requestDisconnect: () -> Void
    ) -> [GanCubeEvent] {
        var events: [GanCubeEvent] = []
        let msg = GanProtocolMessageView(eventMessage)
        let eventType = msg.getBitWord(startBit: 0, bitLength: 8)
        let dataLength = msg.getBitWord(startBit: 8, bitLength: 8)

        switch eventType {
        case 0x01: // MOVE
            if lastSerial != -1 {
                lastLocalTimestamp = timestamp
                let cubeTs = msg.getBitWord(startBit: 16, bitLength: 32, littleEndian: true)
                let moveSerial = msg.getBitWord(startBit: 48, bitLength: 16, littleEndian: true)
                serial = moveSerial

                let direction = msg.getBitWord(startBit: 64, bitLength: 2)
                let faceCode = msg.getBitWord(startBit: 66, bitLength: 6)
                let face = [2, 32, 8, 1, 16, 4].firstIndex(of: faceCode) ?? -1
                if let moveStr = formatMove(face: face, direction: direction) {
                    moveBuffer.append(GanCubeMove(
                        face: face,
                        direction: direction,
                        move: moveStr,
                        serial: moveSerial,
                        localTimestamp: timestamp,
                        cubeTimestamp: cubeTs
                    ))
                }
                events = evictMoveBuffer(sendRawCommand: sendRawCommand, requestDisconnect: requestDisconnect)
            }

        case 0xD1: // MOVE_HISTORY
            let startSerial = msg.getBitWord(startBit: 16, bitLength: 8)
            let count = max(0, (dataLength - 1) * 2)
            for i in 0..<count {
                let faceCode = msg.getBitWord(startBit: 24 + 4 * i, bitLength: 3)
                let face = [1, 5, 3, 0, 4, 2].firstIndex(of: faceCode) ?? -1
                let direction = msg.getBitWord(startBit: 27 + 4 * i, bitLength: 1)
                if let moveStr = formatMove(face: face, direction: direction) {
                    injectMissedMoveToBuffer(GanCubeMove(
                        face: face,
                        direction: direction,
                        move: moveStr,
                        serial: (startSerial - i) & 0xFF,
                        localTimestamp: nil,
                        cubeTimestamp: nil
                    ))
                }
            }
            events = evictMoveBufferWithoutRecovery()

        case 0xED: // FACELETS
            let faceSerial = msg.getBitWord(startBit: 16, bitLength: 16, littleEndian: true)
            serial = faceSerial
            if lastSerial != -1, let lastTs = lastLocalTimestamp, (timestamp - lastTs) > 0.5 {
                checkIfMoveMissed(sendRawCommand: sendRawCommand)
            }
            if lastSerial == -1 {
                lastSerial = faceSerial
            }
            events.append(.facelets(serial: faceSerial))

        case 0xFA...0xFE:
            switch eventType {
            case 0xFA:
                let year = msg.getBitWord(startBit: 24, bitLength: 16, littleEndian: true)
                let month = msg.getBitWord(startBit: 40, bitLength: 8)
                let day = msg.getBitWord(startBit: 48, bitLength: 8)
                hwInfo[eventType] = String(format: "%04d-%02d-%02d", year, month, day)
            case 0xFC:
                var chars: [UInt8] = []
                for i in 0..<max(0, dataLength - 1) {
                    let b = UInt8(msg.getBitWord(startBit: i * 8 + 24, bitLength: 8))
                    if b != 0 { chars.append(b) }
                }
                hwInfo[eventType] = String(bytes: chars, encoding: .utf8) ?? "GAN Cube"
            case 0xFD:
                let swMajor = msg.getBitWord(startBit: 24, bitLength: 4)
                let swMinor = msg.getBitWord(startBit: 28, bitLength: 4)
                hwInfo[eventType] = "\(swMajor).\(swMinor)"
            case 0xFE:
                let hwMajor = msg.getBitWord(startBit: 24, bitLength: 4)
                let hwMinor = msg.getBitWord(startBit: 28, bitLength: 4)
                hwInfo[eventType] = "\(hwMajor).\(hwMinor)"
            default:
                break
            }
            if hwInfo.count == 4 {
                let name = hwInfo[0xFC] ?? "GAN Cube"
                events.append(.hardware(
                    name: name,
                    hardwareVersion: hwInfo[0xFE] ?? "",
                    softwareVersion: hwInfo[0xFD] ?? "",
                    gyroSupported: name == "GAN12uiM"
                ))
            }

        case 0xEF: // BATTERY
            let batteryLevel = msg.getBitWord(startBit: 8 + dataLength * 8, bitLength: 8)
            events.append(.battery(level: min(batteryLevel, 100)))

        case 0xEA: // DISCONNECT
            requestDisconnect()
            events.append(.disconnect)

        default:
            break
        }

        return events
    }
}
