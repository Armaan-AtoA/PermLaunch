import Foundation

public enum GanCubeGeneration: String, Sendable {
    case gen2 = "GAN Gen2"
    case gen3 = "GAN Gen3"
    case gen4 = "GAN Gen4"
    case gan251 = "GAN 251 UI"
    case giiker = "Giiker"
    case gocube = "GoCube"
    case qiyi = "QiYi"
    case moyu32 = "MoYu32"
}

public enum GanCubeDefinitions {
    // GAN Gen2 protocol BLE service & characteristics (GAN 356 i Carry / i Carry E / i Carry S / i 3 / GAN12 ui)
    public static let gen2ServiceUUID = "6e400001-b5a3-f393-e0a9-e50e24dc4179"
    public static let gen2CommandCharacteristicUUID = "28be4a4a-cd67-11e9-a32f-2a2ae2dbcce4"
    public static let gen2StateCharacteristicUUID = "28be4cb6-cd67-11e9-a32f-2a2ae2dbcce4"

    // GAN Gen3 protocol BLE service & characteristics (GAN 356 i Carry 2)
    public static let gen3ServiceUUID = "8653000a-43e6-47b7-9cb0-5fc21d4ae340"
    public static let gen3CommandCharacteristicUUID = "8653000c-43e6-47b7-9cb0-5fc21d4ae340"
    public static let gen3StateCharacteristicUUID = "8653000b-43e6-47b7-9cb0-5fc21d4ae340"

    // GAN Gen4 protocol BLE service & characteristics (GAN12 ui Maglev / GAN14 ui FreePlay / GAN 251 UI)
    public static let gen4ServiceUUID = "00000010-0000-fff7-fff6-fff5fff4fff0"
    public static let gen4CommandCharacteristicUUID = "0000fff5-0000-1000-8000-00805f9b34fb"
    public static let gen4StateCharacteristicUUID = "0000fff6-0000-1000-8000-00805f9b34fb"
    public static let gan251CommandCharacteristicAltUUID = "0000fff7-0000-1000-8000-00805f9b34fb"

    // Giiker protocol BLE services & characteristics
    public static let giikerDataServiceUUID = "0000aadb-0000-1000-8000-00805f9b34fb"
    public static let giikerDataCharacteristicUUID = "0000aadc-0000-1000-8000-00805f9b34fb"
    public static let giikerRWServiceUUID = "0000aaaa-0000-1000-8000-00805f9b34fb"
    public static let giikerWriteCharacteristicUUID = "0000aaac-0000-1000-8000-00805f9b34fb"

    // GoCube / Rubik's Connected / GoCube X
    public static let gocubeServiceUUID = "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
    public static let gocubeWriteCharacteristicUUID = "6e400002-b5a3-f393-e0a9-e50e24dcca9e"
    public static let gocubeReadCharacteristicUUID = "6e400003-b5a3-f393-e0a9-e50e24dcca9e"

    // QiYi Smart Cube
    public static let qiyiServiceUUID = "0000fff0-0000-1000-8000-00805f9b34fb"
    public static let qiyiCubeCharacteristicUUID = "0000fff6-0000-1000-8000-00805f9b34fb"

    // MoYu 32 (WCU / MY22)
    public static let moyu32ServiceUUID = "0783b03e-7735-b5a0-1760-a305d2795cb0"
    public static let moyu32ReadCharacteristicUUID = "0783b03e-7735-b5a0-1760-a305d2795cb1"
    public static let moyu32WriteCharacteristicUUID = "0783b03e-7735-b5a0-1760-a305d2795cb2"

    public static let allServiceUUIDStrings: [String] = [
        gen2ServiceUUID,
        gen3ServiceUUID,
        gen4ServiceUUID,
        giikerDataServiceUUID,
        gocubeServiceUUID,
        qiyiServiceUUID,
        moyu32ServiceUUID
    ]

    public struct EncryptionKeyPair: Sendable {
        public let key: [UInt8]
        public let iv: [UInt8]

        public init(key: [UInt8], iv: [UInt8]) {
            self.key = key
            self.iv = iv
        }
    }

    /// Key used by GAN Gen2, Gen3 and Gen4 cubes
    public static let ganDefaultKey = EncryptionKeyPair(
        key: [0x01, 0x02, 0x42, 0x28, 0x31, 0x91, 0x16, 0x07, 0x20, 0x05, 0x18, 0x54, 0x42, 0x11, 0x12, 0x53],
        iv:  [0x11, 0x03, 0x32, 0x28, 0x21, 0x01, 0x76, 0x27, 0x20, 0x95, 0x78, 0x14, 0x32, 0x12, 0x02, 0x43]
    )

    /// Key used by GAN 251 UI (2x2)
    public static let gan251Key = EncryptionKeyPair(
        key: [0x58, 0x98, 0x61, 0xFC, 0x1F, 0xEC, 0xD7, 0x60, 0x9F, 0x85, 0xD3, 0x62, 0xBE, 0x37, 0x17, 0x2C],
        iv:  [0x7F, 0x61, 0xD0, 0x52, 0x75, 0xC1, 0x39, 0x52, 0x08, 0x2E, 0x54, 0x1D, 0x8A, 0x78, 0x63, 0x4D]
    )

    /// Key used by MoYu AI 2023 (AiCube)
    public static let moyuAiKey = EncryptionKeyPair(
        key: [0x05, 0x12, 0x02, 0x45, 0x02, 0x01, 0x29, 0x56, 0x12, 0x78, 0x12, 0x76, 0x81, 0x01, 0x08, 0x03],
        iv:  [0x01, 0x44, 0x28, 0x06, 0x86, 0x21, 0x22, 0x28, 0x51, 0x05, 0x08, 0x31, 0x82, 0x02, 0x21, 0x06]
    )

    public static func isGan251Device(_ name: String?) -> Bool {
        guard let name else { return false }
        let lower = name.lowercased()
        return lower.hasPrefix("gan251ui") || lower.hasPrefix("ganic251")
    }

    public static func keyPair(forDeviceName name: String?) -> EncryptionKeyPair {
        if isGan251Device(name) {
            return gan251Key
        }
        if let name, name.hasPrefix("AiCube") {
            return moyuAiKey
        }
        return ganDefaultKey
    }

    /// Check if a peripheral name matches known smartcube prefixes
    public static func isLikelyGanCubeName(_ name: String?) -> Bool {
        guard let name else { return false }
        let upper = name.uppercased()
        return upper.hasPrefix("GAN")
            || upper.hasPrefix("MG")
            || upper.hasPrefix("MONSTER")
            || upper.hasPrefix("AICUBE")
            || upper.hasPrefix("GIIKER")
            || upper.hasPrefix("GOCUBE")
            || upper.hasPrefix("RUBIK")
            || upper.hasPrefix("QIYI")
            || upper.hasPrefix("QY-")
            || upper.hasPrefix("MOYU")
            || upper.hasPrefix("WCU")
            || upper.hasPrefix("MY")
    }

    /// Extract MAC address ("XX:XX:XX:XX:XX:XX") from CoreBluetooth CBAdvertisementDataManufacturerDataKey.
    /// In CoreBluetooth, the first 2 bytes are the little-endian Company Identifier Code (CIC).
    /// GAN cubes use CICs in [0x0001..0xFF01] (low byte == 0x01).
    /// Following gan-smart-cube.ts: slice bytes 2..<11 (up to 9 bytes), take last 6 bytes reversed.
    public static func extractMAC(fromManufacturerData data: Data, allowAnyCIC: Bool = false) -> String? {
        guard data.count >= 8 else { return nil }
        if !allowAnyCIC {
            // Check CIC low byte == 0x01 (i.e. (i << 8) | 0x01 in little-endian)
            guard data[data.startIndex] == 0x01 else { return nil }
        }

        let payloadStart = data.index(data.startIndex, offsetBy: 2)
        let payloadEnd = data.index(payloadStart, offsetBy: min(9, data.count - 2))
        let payload = data[payloadStart..<payloadEnd]
        guard payload.count >= 6 else { return nil }

        let lastSix = payload.suffix(6)
        let macBytes = lastSix.reversed()
        return macBytes.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    /// Convert a "XX:XX:XX:XX:XX:XX" MAC string into the 6-byte reversed salt expected by GanCubeEncrypter.
    public static func salt(fromMAC mac: String) -> [UInt8]? {
        let parts = mac
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0 == ":" || $0 == "-" || $0 == " " })
        guard parts.count == 6 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(6)
        for part in parts {
            guard let byte = UInt8(part, radix: 16) else { return nil }
            bytes.append(byte)
        }
        return Array(bytes.reversed())
    }
}

public enum GanCubeCommand: Sendable {
    case requestHardware
    case requestFacelets
    case requestBattery
    case requestReset
}

public struct GanCubeMove: Sendable, Equatable {
    /// Face: 0 - U, 1 - R, 2 - F, 3 - D, 4 - L, 5 - B
    public let face: Int
    /// Direction: 0 - CW, 1 - CCW
    public let direction: Int
    /// Standard notation, e.g. "R", "R'", "U", "U'"
    public let move: String
    public let serial: Int
    public let localTimestamp: TimeInterval?
    public let cubeTimestamp: Int?

    public init(
        face: Int,
        direction: Int,
        move: String,
        serial: Int,
        localTimestamp: TimeInterval?,
        cubeTimestamp: Int?
    ) {
        self.face = face
        self.direction = direction
        self.move = move
        self.serial = serial
        self.localTimestamp = localTimestamp
        self.cubeTimestamp = cubeTimestamp
    }
}

public enum GanCubeEvent: Sendable {
    case move(GanCubeMove)
    case facelets(serial: Int)
    case battery(level: Int)
    case hardware(name: String, hardwareVersion: String, softwareVersion: String, gyroSupported: Bool)
    case disconnect
}

/// Maps internal cube face indices (0: U, 1: R, 2: F, 3: D, 4: L, 5: B)
/// to the user's calibrated orientation based on which internal faces they turned for Right and Up.
public struct CubeOrientationMapper: Sendable, Equatable {
    private static let faceLetters = ["U", "R", "F", "D", "L", "B"]
    private static let internalNormals: [(Int, Int, Int)] = [
        (0,  1,  0), // 0: U
        (1,  0,  0), // 1: R
        (0,  0,  1), // 2: F
        (0, -1,  0), // 3: D
        (-1, 0,  0), // 4: L
        (0,  0, -1)  // 5: B
    ]

    /// Index = internal face (0..5), Value = calibrated user face (0..5)
    public let internalToCalibrated: [Int]
    public let upColorName: String
    public let frontColorName: String

    private static let colorNames = ["Yellow", "Red", "Green", "White", "Orange", "Blue"]

    public static let identity = CubeOrientationMapper(
        internalToCalibrated: [0, 1, 2, 3, 4, 5],
        upColorName: "Yellow",
        frontColorName: "Green"
    )

    private init(internalToCalibrated: [Int], upColorName: String, frontColorName: String) {
        self.internalToCalibrated = internalToCalibrated
        self.upColorName = upColorName
        self.frontColorName = frontColorName
    }

    public var orientationLabel: String {
        "\(frontColorName) Front, \(upColorName) Up"
    }

    /// Returns `nil` if `rawRight` and `rawUp` are the same or opposite faces.
    public init?(rawRight: Int, rawUp: Int) {
        guard rawRight >= 0, rawRight < 6, rawUp >= 0, rawUp < 6 else { return nil }
        let vR = Self.internalNormals[rawRight]
        let vU = Self.internalNormals[rawUp]

        // Must be orthogonal (dot product == 0)
        let dot = vR.0 * vU.0 + vR.1 * vU.1 + vR.2 * vU.2
        guard dot == 0 else { return nil }

        // Front = Right × Up
        let vF = (
            vR.1 * vU.2 - vR.2 * vU.1,
            vR.2 * vU.0 - vR.0 * vU.2,
            vR.0 * vU.1 - vR.1 * vU.0
        )
        let vL = (-vR.0, -vR.1, -vR.2)
        let vD = (-vU.0, -vU.1, -vU.2)
        let vB = (-vF.0, -vF.1, -vF.2)

        let calibratedNormals: [(Int, Int, Int)] = [vU, vR, vF, vD, vL, vB]
        var mapping = [Int](repeating: 0, count: 6)
        for internalFace in 0..<6 {
            let n = Self.internalNormals[internalFace]
            guard let calFace = calibratedNormals.firstIndex(where: { $0 == n }) else {
                return nil
            }
            mapping[internalFace] = calFace
        }
        let rawFront = mapping.firstIndex(of: 2) ?? 2
        self.internalToCalibrated = mapping
        self.upColorName = Self.colorNames[rawUp]
        self.frontColorName = Self.colorNames[rawFront]
    }

    public func remap(_ move: GanCubeMove) -> GanCubeMove {
        guard move.face >= 0, move.face < 6 else { return move }
        let calFace = internalToCalibrated[move.face]
        let suffix = (move.direction == 1) ? "'" : ""
        return GanCubeMove(
            face: calFace,
            direction: move.direction,
            move: Self.faceLetters[calFace] + suffix,
            serial: move.serial,
            localTimestamp: move.localTimestamp,
            cubeTimestamp: move.cubeTimestamp
        )
    }
}
