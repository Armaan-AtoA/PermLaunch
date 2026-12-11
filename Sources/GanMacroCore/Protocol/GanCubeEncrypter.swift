import Foundation
import CommonCrypto

public enum GanCubeEncrypterError: Error, LocalizedError {
    case invalidKeyLength
    case invalidIVLength
    case invalidSaltLength
    case dataTooShort
    case cryptoFailed(CCCryptorStatus)

    public var errorDescription: String? {
        switch self {
        case .invalidKeyLength: return "Encryption key must be 16 bytes."
        case .invalidIVLength: return "Encryption IV must be 16 bytes."
        case .invalidSaltLength: return "Salt must be 6 bytes."
        case .dataTooShort: return "Payload must be at least 16 bytes."
        case .cryptoFailed(let status): return "CommonCrypto AES-CBC failed with status \(status)."
        }
    }
}

/// Native Swift port of GanGen2CubeEncrypter / GanGen3CubeEncrypter / GanGen4CubeEncrypter
/// from afedotov/gan-web-bluetooth.
public final class GanCubeEncrypter: @unchecked Sendable {
    private let saltedKey: [UInt8]
    private let saltedIV: [UInt8]

    public init(key: [UInt8], iv: [UInt8], salt: [UInt8]) throws {
        guard key.count == 16 else { throw GanCubeEncrypterError.invalidKeyLength }
        guard iv.count == 16 else { throw GanCubeEncrypterError.invalidIVLength }
        guard salt.count == 6 else { throw GanCubeEncrypterError.invalidSaltLength }

        var k = key
        var v = iv
        for i in 0..<6 {
            k[i] = UInt8((Int(key[i]) + Int(salt[i])) % 0xFF)
            v[i] = UInt8((Int(iv[i]) + Int(salt[i])) % 0xFF)
        }
        self.saltedKey = k
        self.saltedIV = v
    }

    public convenience init(keyPair: GanCubeDefinitions.EncryptionKeyPair, mac: String) throws {
        guard let salt = GanCubeDefinitions.salt(fromMAC: mac) else {
            throw GanCubeEncrypterError.invalidSaltLength
        }
        try self.init(key: keyPair.key, iv: keyPair.iv, salt: salt)
    }

    public func encrypt(_ data: Data) throws -> Data {
        guard data.count >= 16 else { throw GanCubeEncrypterError.dataTooShort }
        var buffer = [UInt8](data)
        try cryptChunk(&buffer, offset: 0, operation: CCOperation(kCCEncrypt))
        if buffer.count > 16 {
            try cryptChunk(&buffer, offset: buffer.count - 16, operation: CCOperation(kCCEncrypt))
        }
        return Data(buffer)
    }

    public func decrypt(_ data: Data) throws -> Data {
        guard data.count >= 16 else { throw GanCubeEncrypterError.dataTooShort }
        var buffer = [UInt8](data)
        if buffer.count > 16 {
            try cryptChunk(&buffer, offset: buffer.count - 16, operation: CCOperation(kCCDecrypt))
        }
        try cryptChunk(&buffer, offset: 0, operation: CCOperation(kCCDecrypt))
        return Data(buffer)
    }

    private func cryptChunk(_ buffer: inout [UInt8], offset: Int, operation: CCOperation) throws {
        let chunkSize = 16
        var outBytes = [UInt8](repeating: 0, count: chunkSize)
        var numBytesProcessed: size_t = 0

        let status = buffer.withUnsafeBytes { bufPtr in
            saltedKey.withUnsafeBytes { keyPtr in
                saltedIV.withUnsafeBytes { ivPtr in
                    CCCrypt(
                        operation,
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(0), // No padding, exact 16-byte CBC block
                        keyPtr.baseAddress,
                        kCCKeySizeAES128,
                        ivPtr.baseAddress,
                        bufPtr.baseAddress!.advanced(by: offset),
                        chunkSize,
                        &outBytes,
                        chunkSize,
                        &numBytesProcessed
                    )
                }
            }
        }

        guard status == kCCSuccess else {
            throw GanCubeEncrypterError.cryptoFailed(status)
        }

        for i in 0..<chunkSize {
            buffer[offset + i] = outBytes[i]
        }
    }
}
