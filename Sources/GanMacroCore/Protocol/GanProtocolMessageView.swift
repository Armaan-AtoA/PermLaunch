import Foundation

/// Bit-level reader matching GanProtocolMessageView in gan-web-bluetooth.
public struct GanProtocolMessageView {
    private let bytes: [UInt8]

    public init(_ data: Data) {
        self.bytes = [UInt8](data)
    }

    public init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// Reads `bitLength` bits starting at `startBit` (MSB-first bit indexing within each byte).
    /// Supports `bitLength <= 8` as well as `16` and `32` (with optional `littleEndian` byte order).
    public func getBitWord(startBit: Int, bitLength: Int, littleEndian: Bool = false) -> Int {
        if bitLength <= 8 {
            return readBits(startBit: startBit, count: bitLength)
        } else if bitLength == 16 || bitLength == 32 {
            let byteCount = bitLength / 8
            var extracted = [UInt8](repeating: 0, count: byteCount)
            for i in 0..<byteCount {
                extracted[i] = UInt8(readBits(startBit: startBit + 8 * i, count: 8))
            }
            if bitLength == 16 {
                let value: UInt16 = littleEndian
                    ? UInt16(extracted[0]) | (UInt16(extracted[1]) << 8)
                    : (UInt16(extracted[0]) << 8) | UInt16(extracted[1])
                return Int(value)
            } else {
                let value: UInt32 = littleEndian
                    ? UInt32(extracted[0])
                        | (UInt32(extracted[1]) << 8)
                        | (UInt32(extracted[2]) << 16)
                        | (UInt32(extracted[3]) << 24)
                    : (UInt32(extracted[0]) << 24)
                        | (UInt32(extracted[1]) << 16)
                        | (UInt32(extracted[2]) << 8)
                        | UInt32(extracted[3])
                return Int(value)
            }
        } else {
            assertionFailure("Unsupported bit word length: \(bitLength)")
            return 0
        }
    }

    private func readBits(startBit: Int, count: Int) -> Int {
        var result = 0
        for offset in 0..<count {
            let bitIndex = startBit + offset
            let byteIndex = bitIndex / 8
            let bitInByte = 7 - (bitIndex % 8)
            let bit = (byteIndex < bytes.count) ? Int((bytes[byteIndex] >> bitInByte) & 1) : 0
            result = (result << 1) | bit
        }
        return result
    }
}
