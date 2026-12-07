import Foundation
import Security

// MARK: - 数据清空 / 导出备份
// 导出 JSON 时对 apiKey 字段做掩码，避免备份文件泄露密钥（密钥请用 SecureConfigStore 加密导出）。
enum DataPortabilityService {
    struct Export: Encodable {
        var app = "DSHMobile"
        var version = 1
        var exportedAt = Date()
        var note = "apiKey 字段已掩码；完整密钥请使用「加密导出 API 配置」单独备份。"
        var keys: [String: String] = [:]
    }

    // 覆盖工程现有全部本地持久化位置（含新增隐私开关）
    private static let defaultsKeys = [
        "dsh_settings", "dsh_sessions", "dsh_queue", "dsh_pending",
        "dsh_memories", "dsh_plugins", "dsh_budget_v1", "dsh_beat",
        "dsh_lock_enabled", "dsh_lock_minutes", "dsh_idle_timeout",
        "dsh_redact_enabled", "dsh_redact_rules", "dsh_privacy_shield",
        "dsh_incognito_no_memory"
    ]

    static func exportJSON() throws -> Data {
        var result = Export()
        for key in defaultsKeys {
            let raw: String
            if let d = UserDefaults.standard.data(forKey: key) {
                raw = String(data: d, encoding: .utf8) ?? d.base64EncodedString() + "(base64)"
            } else if let s = UserDefaults.standard.string(forKey: key) {
                raw = s
            } else if let any = UserDefaults.standard.object(forKey: key) {
                raw = String(describing: any)
            } else {
                continue
            }
            result.keys[key] = maskAPIKeys(in: raw)
        }
        return try JSONEncoder().encode(result)
    }

    /// 先按 JSON 字段名掩码，再走一次通用正则脱敏（覆盖明文 Key）
    private static func maskAPIKeys(in text: String) -> String {
        var out = text
        let pattern = #"("apiKey"\s*:\s*")[^"]*(")"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = out as NSString
            let matches = regex.matches(in: out, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                let replacement = ns.replacementString(for: match, in: ns as String, offset: 0, template: "$1[已隐藏]$2")
                out = (out as NSString).replacingCharacters(in: match.range, with: replacement)
            }
        }
        return SensitiveRedactor.redact(out, enabled: ["apikey"]).text
    }

    /// 一键清除本地数据（含钥匙串、加密目录、无痕临时目录），返回清除项数
    @discardableResult
    static func eraseAll(includeKeychain: Bool = true) -> Int {
        var count = 0
        for key in defaultsKeys where UserDefaults.standard.object(forKey: key) != nil {
            UserDefaults.standard.removeObject(forKey: key)
            count += 1
        }
        if includeKeychain { count += eraseKeychain() }

        if let dir = try? SecureVault.directory(),
           FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.removeItem(at: dir)
            count += 1
        }

        let tmp = FileManager.default.temporaryDirectory
        if let items = try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
            for url in items where url.lastPathComponent.hasPrefix("dsh-incognito-") {
                try? FileManager.default.removeItem(at: url)
                count += 1
            }
        }
        return count
    }

    @discardableResult
    static func eraseKeychain() -> Int {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.dshmobile.keys"
        ]
        return SecItemDelete(query as CFDictionary) == errSecSuccess ? 1 : 0
    }
}
