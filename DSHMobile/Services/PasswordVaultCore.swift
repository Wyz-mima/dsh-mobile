import Foundation
import CryptoKit

// MARK: - 密码安全工具箱（模块前缀 PV，避免与工程内已有类型重名）

/// 随机密码生成配置
struct PVGenerationConfig: Codable {
    var length: Int = 16
    var useUppercase: Bool = true
    var useLowercase: Bool = true
    var useNumbers: Bool = true
    var useSymbols: Bool = true
    var excludeAmbiguous: Bool = false
}

/// 密码强度等级
enum PVStrengthLevel: String, Codable {
    case veryWeak = "非常弱"
    case weak = "弱"
    case medium = "中等"
    case strong = "强"
    case veryStrong = "非常强"
}

/// 密码库条目
struct PVVaultEntry: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var account: String
    var password: String
    var note: String
    var createdAt: Date

    init(title: String,
         password: String,
         account: String = "",
         note: String = "",
         createdAt: Date = Date(),
         id: UUID = UUID()) {
        self.title = title
        self.password = password
        self.account = account
        self.note = note
        self.createdAt = createdAt
        self.id = id
    }
}

/// 强度评估结果
struct PVStrengthResult {
    let entropy: Double
    let score: Int
    let level: PVStrengthLevel
    let poolSize: Int
    let issues: [String]
}

/// 安全概览数据
struct PVSecurityOverview {
    let total: Int
    let averageScore: Int
    let weakCount: Int
    let duplicateCount: Int
    let overallLevel: PVStrengthLevel
}

/// 本地存储错误（不依赖 Swift 标准库不支持的 Result<_, String>）
enum PVVaultError: Error {
    case keyUnavailable
    case encryptionFailed
    case decryptionFailed
}

// MARK: - 密码生成引擎

enum PVGenerator {
    static let lowerSet = "abcdefghijklmnopqrstuvwxyz"
    static let upperSet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    static let digitSet = "0123456789"
    static let symbolSet = "!@#$%^&*()-_=+[]{};:,.?/"
    static let ambiguousSet = "O0oIl1|!`"

    /// 按配置生成候选字符集
    static func characterSets(for config: PVGenerationConfig) -> [[Character]] {
        func cleaned(_ source: String) -> [Character] {
            if config.excludeAmbiguous {
                return Array(source.filter { !ambiguousSet.contains($0) })
            }
            return Array(source)
        }

        var sets: [[Character]] = []
        if config.useLowercase { sets.append(cleaned(lowerSet)) }
        if config.useUppercase { sets.append(cleaned(upperSet)) }
        if config.useNumbers { sets.append(cleaned(digitSet)) }
        if config.useSymbols { sets.append(cleaned(symbolSet)) }
        if sets.isEmpty { sets.append(cleaned(lowerSet)) }
        return sets
    }

    /// 使用系统安全随机数生成密码；每个选中的字符集至少包含一个字符
    static func generate(config: PVGenerationConfig) -> String {
        let sets = characterSets(for: config)
        let pool = sets.flatMap { $0 }
        guard !pool.isEmpty else { return "" }

        let targetLength = max(config.length, sets.count)
        var rng = SystemRandomNumberGenerator()
        var chars: [Character] = []

        for set in sets {
            if let chosen = set.randomElement(using: &rng) {
                chars.append(chosen)
            }
        }
        while chars.count < targetLength {
            if let chosen = pool.randomElement(using: &rng) {
                chars.append(chosen)
            }
        }

        // Fisher-Yates 洗牌，避免必备字符总出现在固定位置
        if chars.count > 1 {
            for i in stride(from: chars.count - 1, through: 1, by: -1) {
                let j = Int.random(in: 0...i, using: &rng)
                chars.swapAt(i, j)
            }
        }
        return String(chars)
    }
}

// MARK: - 强度评估引擎

enum PVStrengthEvaluator {
    /// 熵估算 + 规则评分，返回 0~100 分与等级
    static func evaluate(_ password: String) -> PVStrengthResult {
        var hasLower = false
        var hasUpper = false
        var hasDigit = false
        var hasSymbol = false
        for ch in password {
            if ch.isLowercase {
                hasLower = true
            } else if ch.isUppercase {
                hasUpper = true
            } else if ch.isNumber {
                hasDigit = true
            } else {
                hasSymbol = true
            }
        }

        var poolSize = 0
        if hasLower { poolSize += PVGenerator.lowerSet.count }
        if hasUpper { poolSize += PVGenerator.upperSet.count }
        if hasDigit { poolSize += PVGenerator.digitSet.count }
        if hasSymbol { poolSize += PVGenerator.symbolSet.count }

        let length = password.count
        let entropy = poolSize > 0 ? Double(length) * log2(Double(poolSize)) : 0

        var issues: [String] = []
        var ruleScore = 0

        if length >= 8 {
            ruleScore += 15
        } else {
            issues.append("长度不足 8 位")
        }
        if length >= 12 { ruleScore += 10 }
        if length >= 16 { ruleScore += 10 }

        if hasLower { ruleScore += 10 } else { issues.append("未包含小写字母") }
        if hasUpper { ruleScore += 10 } else { issues.append("未包含大写字母") }
        if hasDigit { ruleScore += 10 } else { issues.append("未包含数字") }
        if hasSymbol { ruleScore += 10 } else { issues.append("未包含符号") }

        let uniqueCount = Set(password).count
        if length > 0 && uniqueCount * 2 < length {
            ruleScore -= 10
            issues.append("存在大量重复字符")
        }

        let entropyScore = min(60, Int(entropy))
        let score = max(0, min(100, entropyScore + ruleScore))

        let level: PVStrengthLevel
        switch score {
        case 0..<30:
            level = .veryWeak
        case 30..<50:
            level = .weak
        case 50..<70:
            level = .medium
        case 70..<85:
            level = .strong
        default:
            level = .veryStrong
        }

        return PVStrengthResult(entropy: entropy,
                                score: score,
                                level: level,
                                poolSize: poolSize,
                                issues: issues)
    }
}

// MARK: - 状态管理 Core

final class PasswordVaultCore: ObservableObject {
    @Published var entries: [PVVaultEntry] = []
    @Published var config: PVGenerationConfig = PVGenerationConfig()
    @Published var searchText: String = ""
    @Published var generatedPassword: String = ""

    private let defaults = UserDefaults.standard
    private let keyStorageKey = "pv_vault_symmetric_key"
    private let blobStorageKey = "pv_vault_encrypted_blob"
    private let configStorageKey = "pv_vault_config_json"

    init() {
        loadConfig()
        loadEntries()
        if generatedPassword.isEmpty {
            generatedPassword = PVGenerator.generate(config: config)
        }
    }

    // MARK: 密钥与持久化（示例级别：密钥存 UserDefaults）

    private func symmetricKey() -> SymmetricKey? {
        if let stored = defaults.data(forKey: keyStorageKey),
           let restored = try? SymmetricKey(data: stored) {
            return restored
        }
        let fresh = SymmetricKey(size: .bits256)
        let keyData = fresh.withUnsafeBytes { Data($0) }
        defaults.set(keyData, forKey: keyStorageKey)
        return fresh
    }

    /// 将整个密码库用 AES-GCM 加密后以 Base64 存入 UserDefaults
    func saveEntries() {
        guard let key = symmetricKey() else { return }
        do {
            let plain = try JSONEncoder().encode(entries)
            let box = try AES.GCM.seal(plain, using: key)
            if let combined = box.combined {
                defaults.set(combined, forKey: blobStorageKey)
            }
        } catch {
            // 示例级别：加密失败时保留内存数据，不做额外处理
        }
    }

    private func loadEntries() {
        guard let key = symmetricKey(),
              let combined = defaults.data(forKey: blobStorageKey) else { return }
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            let plain = try AES.GCM.open(box, using: key)
            entries = try JSONDecoder().decode([PVVaultEntry].self, from: plain)
        } catch {
            entries = []
        }
    }

    func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: configStorageKey)
        }
    }

    private func loadConfig() {
        guard let data = defaults.data(forKey: configStorageKey),
              let decoded = try? JSONDecoder().decode(PVGenerationConfig.self, from: data) else { return }
        config = decoded
    }

    // MARK: 业务操作

    /// 按当前配置重新生成密码
    func generatePassword() {
        generatedPassword = PVGenerator.generate(config: config)
        saveConfig()
    }

    /// 新增条目
    func addEntry(title: String, account: String, password: String, note: String) {
        let entry = PVVaultEntry(title: title,
                                 password: password,
                                 account: account,
                                 note: note)
        entries.append(entry)
        saveEntries()
    }

    /// 删除指定条目
    func deleteEntry(_ entry: PVVaultEntry) {
        entries.removeAll { $0.id == entry.id }
        saveEntries()
    }

    /// 根据搜索词过滤条目
    var filteredEntries: [PVVaultEntry] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return entries }
        return entries.filter { entry in
            entry.title.localizedCaseInsensitiveContains(keyword)
                || entry.account.localizedCaseInsensitiveContains(keyword)
                || entry.note.localizedCaseInsensitiveContains(keyword)
        }
    }

    /// 评估任意密码强度
    func strength(of password: String) -> PVStrengthResult {
        PVStrengthEvaluator.evaluate(password)
    }

    /// 弱密码判定：评分低于 50
    func isWeak(_ entry: PVVaultEntry) -> Bool {
        strength(of: entry.password).score < 50
    }

    /// 重复密码判定：存在相同密码的其他条目
    func isDuplicate(_ entry: PVVaultEntry) -> Bool {
        entries.filter { $0.password == entry.password }.count > 1
    }

    /// 安全评分概览
    var overview: PVSecurityOverview {
        guard !entries.isEmpty else {
            return PVSecurityOverview(total: 0,
                                      averageScore: 0,
                                      weakCount: 0,
                                      duplicateCount: 0,
                                      overallLevel: .veryWeak)
        }
        let scores = entries.map { strength(of: $0.password).score }
        let average = scores.reduce(0, +) / scores.count
        let weak = scores.filter { $0 < 50 }.count
        let duplicate = entries.filter { isDuplicate($0) }.count

        let level: PVStrengthLevel
        switch average {
        case 0..<30:
            level = .veryWeak
        case 30..<50:
            level = .weak
        case 50..<70:
            level = .medium
        case 70..<85:
            level = .strong
        default:
            level = .veryStrong
        }

        return PVSecurityOverview(total: entries.count,
                                  averageScore: average,
                                  weakCount: weak,
                                  duplicateCount: duplicate,
                                  overallLevel: level)
    }
}
