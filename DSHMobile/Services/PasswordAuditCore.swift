import Foundation
import UIKit

// MARK: - 强度等级

/// 密码强度等级：以整数原始值存储，颜色以十六进制字符串保存，避免 Color 参与编解码。
enum PasswordAuditLevel: Int, Codable, CaseIterable, Identifiable, Hashable {
    case veryWeak = 0
    case weak = 1
    case medium = 2
    case strong = 3
    case veryStrong = 4

    var id: Int { return rawValue }

    /// 中文等级名。
    var displayName: String {
        switch self {
        case .veryWeak: return "极弱"
        case .weak: return "弱"
        case .medium: return "中等"
        case .strong: return "强"
        case .veryStrong: return "极强"
        }
    }

    /// 等级对应的十六进制颜色。
    var colorHex: String {
        switch self {
        case .veryWeak: return "#E5484D"
        case .weak: return "#FF8A3D"
        case .medium: return "#F5C518"
        case .strong: return "#46A758"
        case .veryStrong: return "#2E9E5B"
        }
    }

    /// 由 0-100 分数映射等级。
    static func level(for score: Int) -> PasswordAuditLevel {
        switch score {
        case 0..<20: return .veryWeak
        case 20..<40: return .weak
        case 40..<60: return .medium
        case 60..<80: return .strong
        default: return .veryStrong
        }
    }
}

// MARK: - 数据模型

/// 一项弱项说明：标题 + 具体描述 + 是否严重。
struct PasswordAuditIssue: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var detail: String
    var isCritical: Bool

    init(id: UUID = UUID(),
         title: String,
         detail: String,
         isCritical: Bool = false) {
        self.id = id
        self.title = title
        self.detail = detail
        self.isCritical = isCritical
    }
}

/// 单条审计结果。
/// 重要：模型里只保存长度与派生统计，绝不保存密码明文。
struct PasswordAuditResult: Identifiable, Codable, Equatable {
    var id: UUID
    var length: Int
    var score: Int
    var level: PasswordAuditLevel
    var entropyBits: Double
    var charsetSize: Int
    var categoryCount: Int
    var hasLowercase: Bool
    var hasUppercase: Bool
    var hasDigit: Bool
    var hasSymbol: Bool
    var issues: [PasswordAuditIssue]
}

/// 批量审计中的单行结果：只保留打码预览，不含明文。
struct PasswordAuditBatchItem: Identifiable, Equatable {
    var id: UUID
    var index: Int
    var maskedPreview: String
    var result: PasswordAuditResult
}

/// 批量审计的分布统计。
struct PasswordAuditDistribution {
    var total: Int
    var weakCount: Int
    var counts: [PasswordAuditLevel: Int]
    var averageScore: Int
}

/// 需要持久化的只有生成器偏好设置，不含任何密码或口令短语。
struct PasswordAuditSettings: Codable {
    var includeLowercase: Bool = true
    var includeUppercase: Bool = true
    var includeDigit: Bool = true
    var includeSymbol: Bool = false
    var passwordLength: Int = 16
    var generateCount: Int = 5
    var wordCount: Int = 5
}

// MARK: - 纯计算引擎

/// 审计与生成相关的纯函数集合，全部在本地内存中完成。
enum PasswordAuditEngine {
    /// 小写字母池。
    static let lowercaseSet = Array("abcdefghijklmnopqrstuvwxyz")
    /// 大写字母池。
    static let uppercaseSet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    /// 数字池。
    static let digitSet = Array("0123456789")
    /// 符号池（避开空白字符，便于复制与输入）。
    static let symbolSet = Array("!@#$%^&*()-_=+[]{};:,.?/")

    /// 口令短语词库：常见中性名词，便于记忆。
    static let wordPool: [String] = [
        "apple", "river", "mountain", "ocean", "forest", "garden", "planet", "rocket",
        "coffee", "meadow", "breeze", "canyon", "lantern", "puzzle", "tiger", "eagle",
        "panda", "willow", "copper", "silver", "marble", "velvet", "sunny", "misty",
        "quiet", "brave", "gentle", "clever", "bright", "solid", "anchor", "compass",
        "bridge", "castle", "valley", "island", "village", "desert", "thunder", "rainbow",
        "library", "notebook", "guitar", "camera", "market", "ticket", "window", "cookie",
        "pepper", "sugar", "lemon", "olive", "butter", "honey", "winter", "summer",
        "morning", "evening", "station", "journey", "pocket", "shadow", "harbor", "freedom"
    ]

    /// 常见弱密码黑名单（统一小写后比较）。
    static let weakPasswords: Set<String> = [
        "123456", "1234567", "12345678", "123456789", "1234567890", "123123",
        "654321", "111111", "000000", "666666", "888888", "7777777",
        "password", "password1", "passw0rd", "p@ssw0rd", "qwerty", "qwerty123",
        "qazwsx", "zaq12wsx", "1q2w3e4r", "abc123", "abc123456", "a123456",
        "admin", "administrator", "root", "toor", "letmein", "welcome",
        "iloveyou", "monkey", "dragon", "sunshine", "princess", "football",
        "baseball", "trustno1", "master", "hello", "freedom", "whatever",
        "login", "test", "guest", "secret", "changeme"
    ]

    /// 根据字符类别计算字符集大小。
    static func charsetSize(lower: Bool, upper: Bool, digit: Bool, symbol: Bool) -> Int {
        var size = 0
        if lower { size += 26 }
        if upper { size += 26 }
        if digit { size += 10 }
        if symbol { size += 32 }
        return size
    }

    /// 熵值估算：length * log2(字符集大小)。
    static func entropyBits(length: Int, charset: Int) -> Double {
        guard length > 0, charset > 1 else { return 0 }
        return Double(length) * log2(Double(charset))
    }

    /// 检测长度 >= 3 的连续递增或递减字符（如 abc / 321）。
    static func hasSequentialRun(_ chars: [Character]) -> Bool {
        guard chars.count >= 3 else { return false }
        var ascending = 1
        var descending = 1
        for index in 1..<chars.count {
            guard let previous = chars[index - 1].asciiValue,
                  let current = chars[index].asciiValue else {
                ascending = 1
                descending = 1
                continue
            }
            ascending = (current == previous + 1) ? (ascending + 1) : 1
            descending = (current == previous - 1) ? (descending + 1) : 1
            if ascending >= 3 || descending >= 3 { return true }
        }
        return false
    }

    /// 检测长度 >= 3 的重复字符（如 aaa / 111）。
    static func hasRepeatedRun(_ chars: [Character]) -> Bool {
        guard chars.count >= 3 else { return false }
        var run = 1
        for index in 1..<chars.count {
            run = (chars[index] == chars[index - 1]) ? (run + 1) : 1
            if run >= 3 { return true }
        }
        return false
    }

    /// 对单条密码评分；密码仅在调用期间的栈上出现，不写入任何模型。
    static func evaluate(_ password: String) -> PasswordAuditResult {
        let chars = Array(password)
        let length = chars.count
        var lower = false
        var upper = false
        var digit = false
        var symbol = false
        for ch in chars {
            if ch.isLowercase {
                lower = true
            } else if ch.isUppercase {
                upper = true
            } else if ch.isNumber {
                digit = true
            } else {
                symbol = true
            }
        }
        let categoryCount = [lower, upper, digit, symbol].filter { $0 }.count
        let charset = charsetSize(lower: lower, upper: upper, digit: digit, symbol: symbol)
        let entropy = entropyBits(length: length, charset: charset)

        var issues: [PasswordAuditIssue] = []
        if length == 0 {
            issues.append(PasswordAuditIssue(title: "密码为空",
                                             detail: "请输入至少一个字符。",
                                             isCritical: true))
        } else if length < 8 {
            issues.append(PasswordAuditIssue(title: "长度过短",
                                             detail: "当前 \(length) 位，强烈建议至少 12 位。",
                                             isCritical: true))
        } else if length < 12 {
            issues.append(PasswordAuditIssue(title: "长度偏短",
                                             detail: "当前 \(length) 位，建议提升到 12 位以上。",
                                             isCritical: false))
        }

        if categoryCount <= 1 {
            issues.append(PasswordAuditIssue(title: "字符类型单一",
                                             detail: "只使用了 1 类字符，建议混合大小写、数字与符号。",
                                             isCritical: false))
        } else if categoryCount == 2 {
            issues.append(PasswordAuditIssue(title: "字符类型较少",
                                             detail: "只使用了 2 类字符，可再增加一类以提升强度。",
                                             isCritical: false))
        }

        let normalized = password.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if weakPasswords.contains(normalized) {
            issues.append(PasswordAuditIssue(title: "命中常见弱密码",
                                             detail: "该密码在常见弱密码黑名单中，请立即更换。",
                                             isCritical: true))
        }
        if hasSequentialRun(chars) {
            issues.append(PasswordAuditIssue(title: "存在连续字符",
                                             detail: "包含 abc / 123 之类的连续序列，容易被猜解。",
                                             isCritical: false))
        }
        if hasRepeatedRun(chars) {
            issues.append(PasswordAuditIssue(title: "存在重复字符",
                                             detail: "包含 aaa / 111 之类的连续重复，熵值偏低。",
                                             isCritical: false))
        }

        // 评分：长度 30 + 熵值 35 + 字符类别 20 + 基础 15，再按弱项扣分。
        var score = 0.0
        score += min(Double(length) / 16.0, 1.0) * 30.0
        score += min(entropy / 80.0, 1.0) * 35.0
        score += Double(categoryCount) / 4.0 * 20.0
        score += 15.0
        for issue in issues {
            score -= issue.isCritical ? 20.0 : 8.0
        }
        let safeScore = Int(max(0, min(100, score.rounded())))

        return PasswordAuditResult(id: UUID(),
                                   length: length,
                                   score: safeScore,
                                   level: PasswordAuditLevel.level(for: safeScore),
                                   entropyBits: entropy,
                                   charsetSize: charset,
                                   categoryCount: categoryCount,
                                   hasLowercase: lower,
                                   hasUppercase: upper,
                                   hasDigit: digit,
                                   hasSymbol: symbol,
                                   issues: issues)
    }

    /// 安全随机生成密码；使用 SystemRandomNumberGenerator，不依赖 CryptoKit。
    /// - Returns: 生成结果；未勾选任何字符类型时返回 nil。
    static func generatePassword(length: Int,
                                 lower: Bool,
                                 upper: Bool,
                                 digit: Bool,
                                 symbol: Bool) -> String? {
        var groups: [[Character]] = []
        if lower { groups.append(lowercaseSet) }
        if upper { groups.append(uppercaseSet) }
        if digit { groups.append(digitSet) }
        if symbol { groups.append(symbolSet) }
        guard !groups.isEmpty else { return nil }

        let safeLength = max(4, min(length, 64))
        var rng = SystemRandomNumberGenerator()
        var result: [Character] = []
        // 每个勾选的类别至少出现一次。
        for group in groups {
            result.append(group[Int.random(in: 0..<group.count, using: &rng)])
        }
        let all = groups.flatMap { $0 }
        while result.count < safeLength {
            result.append(all[Int.random(in: 0..<all.count, using: &rng)])
        }
        // Fisher-Yates 洗牌，消除"保障字符"固定在前几位造成的偏置。
        if result.count > 1 {
            for index in (1..<result.count).reversed() {
                let swapIndex = Int.random(in: 0...index, using: &rng)
                result.swapAt(index, swapIndex)
            }
        }
        return String(result)
    }

    /// 从词库随机组合 4-6 个单词生成口令短语。
    static func generatePassphrase(count: Int) -> String {
        let safeCount = max(4, min(count, 6))
        var rng = SystemRandomNumberGenerator()
        var words: [String] = []
        for _ in 0..<safeCount {
            words.append(wordPool[Int.random(in: 0..<wordPool.count, using: &rng)])
        }
        return words.joined(separator: "-")
    }

    /// 批量审计列表使用的打码预览：只含圆点与长度，不含任何明文字符。
    static func maskedPreview(of password: String) -> String {
        let count = password.count
        if count == 0 { return "（空）" }
        let dots = String(repeating: "•", count: min(count, 12))
        return dots + "（\(count) 位）"
    }
}

// MARK: - 状态管理

/// 密码强度审计工具箱核心：本地评分、随机生成、批量审计与偏好持久化。
/// 隐私约束：只持久化生成偏好；密码明文只作为参数在内存中短暂存在。
class PasswordAuditCore: ObservableObject {
    // 生成器偏好（唯一会被持久化的内容）。
    @Published var includeLowercase: Bool = true { didSet { saveSettings() } }
    @Published var includeUppercase: Bool = true { didSet { saveSettings() } }
    @Published var includeDigit: Bool = true { didSet { saveSettings() } }
    @Published var includeSymbol: Bool = false { didSet { saveSettings() } }
    @Published var passwordLength: Int = 16 { didSet { saveSettings() } }
    @Published var generateCount: Int = 5 { didSet { saveSettings() } }
    @Published var wordCount: Int = 5 { didSet { saveSettings() } }

    // 内存中的计算结果，全部不落盘。
    @Published private(set) var lastResult: PasswordAuditResult? = nil
    @Published private(set) var generatedPasswords: [String] = []
    @Published private(set) var passphrases: [String] = []
    @Published private(set) var batchItems: [PasswordAuditBatchItem] = []

    private let storageKey = "PasswordAudit.Settings.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(PasswordAuditSettings.self, from: data) {
            self.includeLowercase = decoded.includeLowercase
            self.includeUppercase = decoded.includeUppercase
            self.includeDigit = decoded.includeDigit
            self.includeSymbol = decoded.includeSymbol
            self.passwordLength = decoded.passwordLength
            self.generateCount = decoded.generateCount
            self.wordCount = decoded.wordCount
        }
    }

    // MARK: 本地持久化

    /// 将生成偏好写入 UserDefaults（只含布尔与整数）。
    private func saveSettings() {
        let settings = PasswordAuditSettings(includeLowercase: includeLowercase,
                                             includeUppercase: includeUppercase,
                                             includeDigit: includeDigit,
                                             includeSymbol: includeSymbol,
                                             passwordLength: passwordLength,
                                             generateCount: generateCount,
                                             wordCount: wordCount)
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // MARK: 审计

    /// 评估单条密码并缓存结果（缓存的是派生数据，不是明文）。
    @discardableResult
    func evaluate(password: String) -> PasswordAuditResult {
        let result = PasswordAuditEngine.evaluate(password)
        lastResult = result
        return result
    }

    /// 逐行审计多行密码；结果只保留打码预览。
    func auditBatch(_ text: String) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        var items: [PasswordAuditBatchItem] = []
        for line in lines {
            let candidate = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !candidate.isEmpty else { continue }
            let result = PasswordAuditEngine.evaluate(candidate)
            items.append(PasswordAuditBatchItem(id: UUID(),
                                                index: items.count + 1,
                                                maskedPreview: PasswordAuditEngine.maskedPreview(of: candidate),
                                                result: result))
        }
        batchItems = items
    }

    /// 批量结果的等级分布统计。
    func distribution() -> PasswordAuditDistribution {
        var counts: [PasswordAuditLevel: Int] = [:]
        var totalScore = 0
        for item in batchItems {
            counts[item.result.level, default: 0] += 1
            totalScore += item.result.score
        }
        let weak = counts[.veryWeak, default: 0] + counts[.weak, default: 0]
        let average = batchItems.isEmpty ? 0 : totalScore / batchItems.count
        return PasswordAuditDistribution(total: batchItems.count,
                                         weakCount: weak,
                                         counts: counts,
                                         averageScore: average)
    }

    // MARK: 生成

    /// 按当前偏好批量生成密码。
    func generatePasswords() {
        let count = max(1, min(generateCount, 20))
        generatedPasswords = (0..<count).compactMap { _ in
            return PasswordAuditEngine.generatePassword(length: passwordLength,
                                                        lower: includeLowercase,
                                                        upper: includeUppercase,
                                                        digit: includeDigit,
                                                        symbol: includeSymbol)
        }
    }

    /// 按当前单词数量批量生成口令短语。
    func generatePassphrases() {
        let count = max(1, min(generateCount, 20))
        passphrases = (0..<count).map { _ in
            return PasswordAuditEngine.generatePassphrase(count: wordCount)
        }
    }

    // MARK: 辅助

    /// 清空所有内存中的敏感结果与生成物，偏好设置保留。
    func clearSensitiveData() {
        lastResult = nil
        batchItems = []
        generatedPasswords = []
        passphrases = []
    }

    /// 复制到系统剪贴板（生成结果由用户主动触发复制）。
    func copyToPasteboard(_ value: String) {
        UIPasteboard.general.string = value
    }

    /// 一次性复制全部已生成密码。
    func copyAllPasswords() {
        guard !generatedPasswords.isEmpty else { return }
        copyToPasteboard(generatedPasswords.joined(separator: "\n"))
    }

    /// 一次性复制全部口令短语。
    func copyAllPassphrases() {
        guard !passphrases.isEmpty else { return }
        copyToPasteboard(passphrases.joined(separator: "\n"))
    }
}
