import Foundation
import Security

/// 用 OA 登录页内置的 RSA 公钥加密密码（PKCS#1 v1.5 + Base64）
enum RSAEncryptor {
    enum EncryptError: LocalizedError {
        case invalidKey
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .invalidKey: return "OA 公钥格式无效"
            case .failed(let m): return "密码加密失败：\(m)"
            }
        }
    }

    static func encrypt(_ plaintext: String, publicKeyBase64: String) throws -> String {
        guard let keyData = Data(base64Encoded: publicKeyBase64),
              let pkcs1 = pkcs1PublicKey(fromSPKI: keyData) else {
            throw EncryptError.invalidKey
        }

        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits as String: keyData.count * 8,
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(pkcs1 as CFData, attributes as CFDictionary, &error) else {
            throw EncryptError.invalidKey
        }

        guard let plainData = plaintext.data(using: .utf8),
              let encrypted = SecKeyCreateEncryptedData(key, .rsaEncryptionPKCS1, plainData as CFData, &error) else {
            let message = error?.takeRetainedValue().localizedDescription ?? "未知错误"
            throw EncryptError.failed(message)
        }
        return (encrypted as Data).base64EncodedString()
    }

    /// 从 X.509 SubjectPublicKeyInfo 中剥出 PKCS#1 RSAPublicKey
    private static func pkcs1PublicKey(fromSPKI data: Data) -> Data? {
        var bytes = [UInt8](data)
        var index = 0

        guard index < bytes.count, bytes[index] == 0x30 else { return nil }
        index += 1
        guard let outerLength = readLength(bytes, &index) else { return nil }
        guard index < bytes.count, bytes[index] == 0x30 else { return nil }
        index += 1
        guard let algorithmLength = readLength(bytes, &index) else { return nil }
        index += algorithmLength
        guard index < bytes.count, bytes[index] == 0x03 else { return nil }
        index += 1
        guard let bitStringLength = readLength(bytes, &index) else { return nil }
        guard index < bytes.count else { return nil }
        index += 1 // 跳过 unused-bits 字节
        let remaining = bitStringLength - 1
        guard remaining > 0, index + remaining <= bytes.count else { return nil }

        let total = index + remaining
        guard total <= bytes.count, outerLength >= 0 else { return nil }
        return Data(bytes[index..<total])
    }

    private static func readLength(_ bytes: [UInt8], _ index: inout Int) -> Int? {
        guard index < bytes.count else { return nil }
        let first = bytes[index]
        index += 1
        if first & 0x80 == 0 {
            return Int(first)
        }
        let count = Int(first & 0x7F)
        guard count > 0, count <= 4, index + count <= bytes.count else { return nil }
        var value = 0
        for _ in 0..<count {
            value = (value << 8) | Int(bytes[index])
            index += 1
        }
        return value
    }
}
