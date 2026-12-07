import Foundation
import CryptoKit

// MARK: - 本地数据加密（CryptoKit AES-256-GCM，iOS 14+ 自带，无需 bridging header）
// 安全等级：AEAD 认证加密 + 32 字节主密钥存钥匙串(WhenUnlockedThisDeviceOnly) + iOS 文件保护。
// 不防：越狱后的运行时内存读取、已解锁状态下的本机恶意 App、iCloud 同步（本实现不上传）。
enum SecureVault {
    enum VaultError: Error {
        case encodeFailed
        case decodeFailed
    }

    private static let keyTag = "dsh.vault.masterkey"
    private static let directoryName = "DSHSecure"

    private static func masterKey() -> SymmetricKey {
        if let b64 = KeychainStore.get(keyTag),
           let raw = Data(base64Encoded: b64), raw.count == 32 {
            return SymmetricKey(data: raw)
        }
        let fresh = SymmetricKey(size: .bits256)
        let rawData = fresh.withUnsafeBytes { Data($0) }
        KeychainStore.set(rawData.base64EncodedString(), for: keyTag)
        return fresh
    }

    /// 明文 -> combined box（nonce + ciphertext + tag）
    static func seal(_ text: String) throws -> Data {
        let key = masterKey()
        let box = try AES.GCM.seal(Data(text.utf8), using: key)
        guard let combined = box.combined else { throw VaultError.encodeFailed }
        return combined
    }

    /// combined box -> 明文；tag 校验失败会抛错
    static func open(_ data: Data) throws -> String {
        let box = try AES.GCM.SealedBox(combined: data)
        let plain = try AES.GCM.open(box, using: keychainKeyForOpen())
        guard let text = String(data: plain, encoding: .utf8) else { throw VaultError.decodeFailed }
        return text
    }

    // 与 masterKey() 同源，拆开写便于说明：解密失败不会误生成新密钥
    private static func keychainKeyForOpen() -> SymmetricKey {
        if let b64 = KeychainStore.get(keyTag),
           let raw = Data(base64Encoded: b64), raw.count == 32 {
            return SymmetricKey(data: raw)
        }
        return SymmetricKey(size: .bits256)
    }

    static func directory() throws -> URL {
        let fm = FileManager.default
        let base = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                              appropriateFor: nil, create: true)
        let dir = base.appendingPathComponent(directoryName, isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    @discardableResult
    static func writeEncrypted(_ text: String, named name: String) throws -> URL {
        let url = try directory().appendingPathComponent(name, isDirectory: false)
        try seal(text).write(to: url, options: .atomic)
        // 文件级保护：即使加密层被绕过，锁屏时文件也不可读
        try? (url as NSURL).setResourceValue(URLFileProtection.complete, forKey: .fileProtectionKey)
        return url
    }

    static func readEncrypted(named name: String) throws -> String {
        let url = try directory().appendingPathComponent(name, isDirectory: false)
        return try open(Data(contentsOf: url))
    }

    /// 便捷：把任意 Codable 对象加密落盘
    @discardableResult
    static func writeJSON<T: Encodable>(_ value: T, named name: String) throws -> URL {
        let data = try JSONEncoder().encode(value)
        guard let text = String(data: data, encoding: .utf8) else { throw VaultError.encodeFailed }
        return try writeEncrypted(text, named: name)
    }
}
