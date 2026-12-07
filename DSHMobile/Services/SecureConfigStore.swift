import Foundation
import Security
import CryptoKit

// MARK: - Keychain 统一管理所有 API 配置 + 加密导入导出
// 以 extension 方式扩展既有 KeychainStore，不修改原文件。
// 明文 apiKey 只进钥匙串；备份 JSON 内 apiKey 一律为空串，密钥用 AES-256-GCM + HKDF-SHA256 加密。
extension KeychainStore {
    struct ConfigEntry: Codable {
        var id: String
        var name: String
        var baseURL: String
        var model: String
        var effort: String
        var enabled: Bool
        var apiKey: String = "" // 归档内永不存明文
    }

    struct ConfigArchive: Codable {
        var version: Int = 1
        var exportedAt: Date = Date()
        var entries: [ConfigEntry] = []
    }

    enum ExportError: Error {
        case sealFailed
        case badFormat
        case badPassphrase
    }

    private static let keyPrefix = "dsh.apikey."
    private static let serviceName = "com.dshmobile.keys" // 与 KeychainStore.service 同值；private 不可跨文件访问
    private static let magic = "DSH1"
    private static let saltByteCount = 16
    private static let info = Data("dsh.config.export.v1".utf8)

    static func keyAccount(for id: String) -> String { keyPrefix + id }

    @discardableResult
    static func storeAPIKey(_ key: String, for id: String) -> Bool {
        guard !key.isEmpty else { return false }
        set(key, for: keyAccount(for: id))
        return true
    }

    static func apiKey(for id: String) -> String? { get(keyAccount(for: id)) }
    static func deleteAPIKey(for id: String) { delete(keyAccount(for: id)) }

    /// 列出本 App 在钥匙串中托管的所有 API Key 账号
    static func managedKeyAccounts() -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let rows = item as? [[String: Any]] else { return [] }
        return rows.compactMap { $0[kSecAttrAccount as String] as? String }
                   .filter { $0.hasPrefix(keyPrefix) }
    }

    /// 把 UserDefaults「dsh_settings」里现存的明文 Key 搬到钥匙串（不改动原存储，由调用方决定是否清空）
    @discardableResult
    static func migratePlaintextKeys() -> Int {
        var count = 0
        guard let data = UserDefaults.standard.data(forKey: "dsh_settings"),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return 0 }

        func take(_ id: String, _ key: Any?) {
            guard let k = key as? String, !k.isEmpty, storeAPIKey(k, for: id) else { return }
            count += 1
        }
        take("default", obj["apiKey"])

        let profiles = obj["apiProfiles"] as? [[String: Any]] ?? []
        for (i, p) in profiles.enumerated() {
            take(String(p["id"] as? String ?? "profile-\(i)"), p["apiKey"])
        }
        let endpoints = obj["endpoints"] as? [[String: Any]] ?? []
        for (i, e) in endpoints.enumerated() {
            take(String(e["id"] as? String ?? "endpoint-\(i)"), e["apiKey"])
        }
        return count
    }

    /// 从设置快照构造归档（apiKey 留空，仅保留非敏感元数据）
    static func buildArchive() -> ConfigArchive {
        var archive = ConfigArchive()
        guard let data = UserDefaults.standard.data(forKey: "dsh_settings"),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return archive }
        let profiles = obj["apiProfiles"] as? [[String: Any]] ?? []
        for (i, p) in profiles.enumerated() {
            archive.entries.append(ConfigEntry(
                id: String(p["id"] as? String ?? "profile-\(i)"),
                name: p["name"] as? String ?? "",
                baseURL: p["baseURL"] as? String ?? "",
                model: p["model"] as? String ?? "",
                effort: p["effort"] as? String ?? "none",
                enabled: p["enabled"] as? Bool ?? true,
                apiKey: ""
            ))
        }
        return archive
    }

    /// 打包并加密：文件头 DSH1(4B) + salt(16B) + AES.GCM combined box
    static func encryptedArchive(passphrase: String) throws -> Data {
        var archive = buildArchive()
        for i in archive.entries.indices {
            archive.entries[i].apiKey = apiKey(for: archive.entries[i].id) ?? ""
        }
        return try encryptedExport(archive, passphrase: passphrase)
    }

    static func encryptedExport(_ archive: ConfigArchive, passphrase: String) throws -> Data {
        let plain = try JSONEncoder().encode(archive)
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let key: SymmetricKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(passphrase.utf8)),
            salt: salt,
            info: info,
            outputByteCount: 32
        )
        let box = try AES.GCM.seal(plain, using: key)
        guard let combined = box.combined else { throw ExportError.sealFailed }
        var out = Data(magic.utf8)
        out.append(salt)
        out.append(combined)
        return out
    }

    static func importEncrypted(_ data: Data, passphrase: String) throws -> ConfigArchive {
        let headLength = magic.utf8.count + saltByteCount
        guard data.count > headLength,
              String(data: data.prefix(magic.utf8.count), encoding: .utf8) == magic else {
            throw ExportError.badFormat
        }
        let salt = data.subdata(in: magic.utf8.count..<headLength)
        let combined = data.subdata(in: headLength..<data.count)
        let key: SymmetricKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(passphrase.utf8)),
            salt: salt,
            info: info,
            outputByteCount: 32
        )
        let box = try AES.GCM.SealedBox(combined: combined)
        let plain = try AES.GCM.open(box, using: key)
        return try JSONDecoder().decode(ConfigArchive.self, from: plain)
    }

    /// 把归档里的密钥写入钥匙串，返回写入个数
    @discardableResult
    static func applyArchive(_ archive: ConfigArchive) -> Int {
        var count = 0
        for entry in archive.entries where !entry.apiKey.isEmpty {
            if storeAPIKey(entry.apiKey, for: entry.id) { count += 1 }
        }
        return count
    }

    /// 合并归档的元数据回 dsh_settings（按 id 去重，不删除现有配置）
    static func mergeArchiveIntoSettings(_ archive: ConfigArchive) {
        guard let data = UserDefaults.standard.data(forKey: "dsh_settings"),
              var obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        var list = obj["apiProfiles"] as? [[String: Any]] ?? []
        var known = Set(list.compactMap { $0["id"] as? String })
        for e in archive.entries where !known.contains(e.id) {
            list.append([
                "id": e.id, "name": e.name, "baseURL": e.baseURL,
                "model": e.model, "effort": e.effort, "enabled": e.enabled, "apiKey": ""
            ])
            known.insert(e.id)
        }
        obj["apiProfiles"] = list
        if let merged = try? JSONSerialization.data(withJSONObject: obj) {
            UserDefaults.standard.set(merged, forKey: "dsh_settings")
        }
    }
}
