import Foundation
import CryptoKit
import UIKit

// MARK: - 高级密码生成器核心 PasswordForgeCore
//
// 模块前缀统一为 PasswordForge，避免与工程内已有的「密码安全箱 / 密码强度审计」
// 等能力重名。本模块定位是「生成 + 熵值可视化 + 口令短语 + 批量」：
//   · 可配置字符集的随机密码（长度 / 大小写 / 数字 / 符号 / 排除易混 / 必含各类）
//   · 实时熵值（bit）与强度评估、估算破解时间
//   · 口令短语（passphrase）模式，基于内置词表 + 分隔符
//   · 批量生成、历史记录（可选本地 AES-GCM 加密）、搜索筛选、复制
//
// 类本身不标注主线程隔离特性（便于视图以 @StateObject ... = PasswordForgeCore.shared 引用）。
// 所有随机数使用系统安全随机源（Int.random(in:) / Array.randomElement()），
// 不依赖网络，纯本地可离线工作。

// MARK: - 生成模式

enum PasswordForgeMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case random
    case passphrase

    var id: String { rawValue }

    var label: String {
        switch self {
        case .random: return "随机字符"
        case .passphrase: return "口令短语"
        }
    }

    var symbol: String {
        switch self {
        case .random: return "key.fill"
        case .passphrase: return "textformat.abc"
        }
    }

    var hint: String {
        switch self {
        case .random: return "从可选字符集中按安全随机源逐位生成"
        case .passphrase: return "从内置词表挑词，用分隔符拼接成易记口令"
        }
    }
}

// MARK: - 强度等级

enum PasswordForgeStrength: String, Codable, CaseIterable, Identifiable, Hashable {
    case weak
    case fair
    case strong
    case excellent

    var id: String { rawValue }

    var label: String {
        switch self {
        case .weak: return "很弱"
        case .fair: return "一般"
        case .strong: return "强"
        case .excellent: return "极强"
        }
    }

    var symbol: String {
        switch self {
        case .weak: return "exclamationmark.triangle.fill"
        case .fair: return "exclamationmark.circle.fill"
        case .strong: return "checkmark.circle.fill"
        case .excellent: return "shield.checkered"
        }
    }

    /// 0~3，用于分段强度条
    var score: Int {
        switch self {
        case .weak: return 1
        case .fair: return 2
        case .strong: return 3
        case .excellent: return 4
        }
    }

    static func from(entropy bits: Double) -> PasswordForgeStrength {
        if bits < 40 { return .weak }
        if bits < 60 { return .fair }
        if bits < 80 { return .strong }
        return .excellent
    }
}

// MARK: - 历史记录条目

/// 单条生成历史。id 用 var，便于「复制为新条目」时赋新 id。
struct PasswordForgeEntry: Codable, Identifiable, Hashable {
    var id: UUID
    var password: String
    var entropy: Double
    var strength: PasswordForgeStrength
    var createdAt: Date
    var mode: PasswordForgeMode
    var length: Int
    var note: String
    var isFavorite: Bool

    init(
        id: UUID = UUID(),
        password: String,
        entropy: Double,
        strength: PasswordForgeStrength,
        createdAt: Date = Date(),
        mode: PasswordForgeMode,
        length: Int,
        note: String = "",
        isFavorite: Bool = false
    ) {
        self.id = id
        self.password = password
        self.entropy = entropy
        self.strength = strength
        self.createdAt = createdAt
        self.mode = mode
        self.length = length
        self.note = note
        self.isFavorite = isFavorite
    }
}

// MARK: - 生成配置

/// 所有带默认值，支持零参数构造 PasswordForgeConfig()
struct PasswordForgeConfig: Codable, Hashable {
    var length: Int = 16
    var includeUppercase: Bool = true
    var includeLowercase: Bool = true
    var includeDigits: Bool = true
    var includeSymbols: Bool = true
    var excludeAmbiguous: Bool = false
    var requireEachClass: Bool = true
    var customSymbols: String = ""

    var mode: PasswordForgeMode = .random
    var wordCount: Int = 4
    var wordSeparator: String = "-"
    var randomSeparator: Bool = false
    var capitalizeWords: Bool = false
    var includeWordDigit: Bool = false
}

// MARK: - 核心类

final class PasswordForgeCore: ObservableObject {

    static let shared = PasswordForgeCore()

    // MARK: Published 状态

    @Published var config: PasswordForgeConfig
    @Published var history: [PasswordForgeEntry]
    @Published var batchResults: [PasswordForgeEntry]
    @Published var lastEntry: PasswordForgeEntry?
    @Published var batchSize: Int
    @Published var encryptionEnabled: Bool
    @Published var maskPreview: Bool
    @Published var totalGenerated: Int
    @Published var toastMessage: String

    // MARK: 常量

    private let uppercaseChars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    private let lowercaseChars = "abcdefghijklmnopqrstuvwxyz"
    private let digitChars = "0123456789"
    private let symbolChars = "!@#$%^&*()-_=+[]{};:,.<>?/~"
    private let ambiguousChars = "IlO0o1|`"

    /// 口令短语分隔符候选（随机分隔符模式下使用）
    private let passphraseSeparators = ["-", "_", ".", "~", "+", "="]

    /// 内置口令短语词表（运行时以实际数量计熵，故无需硬编码数量）
    private let wordList: [String] = [
        "apple", "river", "mountain", "ocean", "forest", "planet", "rocket", "galaxy",
        "tiger", "eagle", "wolf", "panda", "koala", "falcon", "shark", "whale",
        "castle", "bridge", "tunnel", "garden", "island", "desert", "canyon", "valley",
        "lantern", "pencil", "window", "marble", "copper", "silver", "golden", "crystal",
        "coffee", "pepper", "honey", "sugar", "lemon", "mango", "berry", "olive",
        "breeze", "thunder", "rainbow", "sunset", "midnight", "morning", "winter", "summer",
        "compass", "anchor", "ladder", "puzzle", "cipher", "signal", "rocket", "orbit",
        "quiet", "brave", "clever", "gentle", "swift", "bright", "calm", "wild",
        "canvas", "violin", "trumpet", "piano", "drum", "flute", "guitar", "harp",
        "pebble", "boulder", "stream", "waterfall", "meadow", "prairie", "jungle", "cloud"
    ]

    // MARK: UserDefaults Key

    private let kConfig = "PasswordForge.config"
    private let kHistory = "PasswordForge.history"
    private let kBatch = "PasswordForge.batch"
    private let kBatchSize = "PasswordForge.batchSize"
    private let kEncryption = "PasswordForge.encryption"
    private let kHistoryEncrypted = "PasswordForge.historyEncrypted"
    private let kMask = "PasswordForge.mask"
    private let kTotal = "PasswordForge.total"
    private let kKey = "PasswordForge.machineKey"
    private let kToast = "PasswordForge.toast"

    private let maxHistoryCount = 80

    // MARK: 生命周期

    private init() {
        config = UserDefaults.standard.loadJSON(PasswordForgeConfig.self, key: kConfig) ?? PasswordForgeConfig()
        batchSize = UserDefaults.standard.loadJSON(Int.self, key: kBatchSize) ?? 5
        encryptionEnabled = UserDefaults.standard.bool(forKey: kEncryption)
        maskPreview = UserDefaults.standard.bool(forKey: kMask)
        totalGenerated = UserDefaults.standard.loadJSON(Int.self, key: kTotal) ?? 0
        toastMessage = ""

        let stored = UserDefaults.standard.loadJSON([PasswordForgeEntry].self, key: kHistory) ?? []
        let wasEncrypted = UserDefaults.standard.bool(forKey: kHistoryEncrypted)
        // 先初始化全部存储属性，之后闭包才允许捕获 self
        history = stored
        batchResults = UserDefaults.standard.loadJSON([PasswordForgeEntry].self, key: kBatch) ?? []
        if wasEncrypted {
            history = stored.map { entry in
                var copy = entry
                copy.password = unseal(entry.password) ?? entry.password
                return copy
            }
        }
    }

    // MARK: - 配置修改（带边界约束）

    func setLength(_ value: Int) {
        config.length = min(64, max(4, value))
        persistConfig()
    }

    func setWordCount(_ value: Int) {
        config.wordCount = min(12, max(2, value))
        persistConfig()
    }

    func setMode(_ mode: PasswordForgeMode) {
        config.mode = mode
        persistConfig()
    }

    func setCustomSymbols(_ text: String) {
        config.customSymbols = String(text.prefix(40))
        persistConfig()
    }

    func setSeparator(_ text: String) {
        let cleaned = String(text.prefix(3))
        config.wordSeparator = cleaned.isEmpty ? "-" : cleaned
        persistConfig()
    }

    func toggle(_ key: PasswordForgeToggle) {
        switch key {
        case .uppercase: config.includeUppercase.toggle()
        case .lowercase: config.includeLowercase.toggle()
        case .digits: config.includeDigits.toggle()
        case .symbols: config.includeSymbols.toggle()
        case .ambiguous: config.excludeAmbiguous.toggle()
        case .requireEach: config.requireEachClass.toggle()
        case .randomSeparator: config.randomSeparator.toggle()
        case .capitalize: config.capitalizeWords.toggle()
        case .wordDigit: config.includeWordDigit.toggle()
        }
        persistConfig()
    }

    func setBatchSize(_ value: Int) {
        batchSize = min(50, max(1, value))
        UserDefaults.standard.set(try? JSONEncoder().encode(batchSize), forKey: kBatchSize)
    }

    func setMask(_ enabled: Bool) {
        maskPreview = enabled
        UserDefaults.standard.set(enabled, forKey: kMask)
    }

    func setEncryption(_ enabled: Bool) {
        encryptionEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: kEncryption)
        persistHistory()
        showToast(enabled ? "历史记录已启用本地加密" : "历史记录已改为明文存储")
    }

    // MARK: - 字符集与熵值

    /// 当前启用的各个字符类（已按排除易混过滤），用于生成与熵值计算
    private func activeClassPools() -> [String] {
        var pools: [String] = []
        func clean(_ source: String) -> String {
            guard config.excludeAmbiguous else { return source }
            return source.filter { !ambiguousChars.contains($0) }
        }
        if config.includeUppercase { pools.append(clean(uppercaseChars)) }
        if config.includeLowercase { pools.append(clean(lowercaseChars)) }
        if config.includeDigits { pools.append(clean(digitChars)) }
        if config.includeSymbols {
            let custom = config.customSymbols.filter { !$0.isWhitespace }
            pools.append(clean(symbolChars) + custom)
        }
        return pools.filter { !$0.isEmpty }
    }

    /// 当前随机密码的候选池大小
    var currentPoolSize: Int {
        activeClassPools().reduce(0) { $0 + $1.count }
    }

    /// 实时熵值（bit）
    var currentEntropy: Double {
        switch config.mode {
        case .random:
            return randomEntropy(length: config.length, pools: activeClassPools())
        case .passphrase:
            return passphraseEntropy()
        }
    }

    /// 随机模式熵值：必含各类时用容斥原理精算，否则 length * log2(pool)
    private func randomEntropy(length: Int, pools: [String]) -> Double {
        let sizes = pools.map { $0.count }
        let total = Double(sizes.reduce(0, +))
        guard total > 0, length > 0 else { return 0 }
        guard config.requireEachClass, sizes.count > 1 else {
            return Double(length) * log2(total)
        }
        let k = sizes.count
        var count = 0.0
        for mask in 0..<(1 << k) {
            var removed = 0
            var selected = 0
            for i in 0..<k where (mask & (1 << i)) != 0 {
                removed += sizes[i]
                selected += 1
            }
            let remained = total - Double(removed)
            let term = pow(remained, Double(length))
            count += (selected % 2 == 0 ? 1.0 : -1.0) * term
        }
        guard count > 0 else { return Double(length) * log2(total) }
        return log2(count)
    }

    /// 口令短语熵值：词数 * log2(词表量) + 分隔符熵 + 数字位熵
    private func passphraseEntropy() -> Double {
        let words = Double(wordList.count)
        guard words > 0 else { return 0 }
        var bits = Double(config.wordCount) * log2(words)
        if config.randomSeparator {
            bits += Double(max(0, config.wordCount - 1)) * log2(Double(passphraseSeparators.count))
        }
        if config.includeWordDigit { bits += log2(10.0) }
        return bits
    }

    /// 当前强度
    var currentStrength: PasswordForgeStrength {
        PasswordForgeStrength.from(entropy: currentEntropy)
    }

    /// 破解时间估计（按离线高速猜测 1e10 次/秒，取默认暴力搜索一半空间）
    func crackTimeDescription(bits: Double) -> String {
        guard bits > 0 else { return "无法估计" }
        let guessesPerSecond = 1.0e10
        let seconds = pow(2.0, bits - 1.0) / guessesPerSecond
        if seconds < 1 { return "瞬间" }
        if seconds < 60 { return "约 \(Int(seconds)) 秒" }
        if seconds < 3600 { return "约 \(Int(seconds / 60)) 分钟" }
        if seconds < 86400 { return "约 \(Int(seconds / 3600)) 小时" }
        if seconds < 31536000 { return "约 \(Int(seconds / 86400)) 天" }
        if seconds < 31536000 * 100 { return "约 \(Int(seconds / 31536000)) 年" }
        return "超过一个世纪"
    }

    // MARK: - 生成

    /// 生成一条随机密码或口令短语，写入历史（返回 Void，便于直接作为按钮 action）
    func generate() {
        let password = config.mode == .random ? generateRandomPassword() : generatePassphrase()
        let bits = currentEntropy
        let entry = PasswordForgeEntry(
            password: password,
            entropy: bits,
            strength: PasswordForgeStrength.from(entropy: bits),
            mode: config.mode,
            length: password.count,
            note: config.mode == .random ? "随机" : "短语"
        )
        lastEntry = entry
        insertEntry(entry)
        totalGenerated += 1
        UserDefaults.standard.set(try? JSONEncoder().encode(totalGenerated), forKey: kTotal)
        showToast("已生成新密码")
    }

    private func generateRandomPassword() -> String {
        let pools = activeClassPools()
        guard !pools.isEmpty else { return "abcdefgh" }
        let all = pools.joined()
        var length = config.length
        var chars: [Character] = []

        if config.requireEachClass {
            for pool in pools {
                if let c = pool.randomElement() { chars.append(c) }
            }
            length = max(length, chars.count)
        }
        while chars.count < length {
            if let c = all.randomElement() { chars.append(c) }
        }
        // Fisher-Yates 洗牌，避免必含字符总出现在固定位置
        for i in stride(from: chars.count - 1, through: 1, by: -1) {
            let j = Int.random(in: 0...i)
            chars.swapAt(i, j)
        }
        return String(chars)
    }

    private func generatePassphrase() -> String {
        guard !wordList.isEmpty else { return "password" }
        var words: [String] = []
        for _ in 0..<config.wordCount {
            guard let word = wordList.randomElement() else { continue }
            words.append(config.capitalizeWords ? word.capitalized : word)
        }
        var result = words.joined(separator: config.randomSeparator
                                  ? (passphraseSeparators.randomElement() ?? config.wordSeparator)
                                  : config.wordSeparator)
        if config.includeWordDigit {
            result += String(Int.random(in: 0...9))
        }
        return result
    }

    /// 批量生成：结果独立存放，不入历史，避免刷屏
    func generateBatch() {
        var results: [PasswordForgeEntry] = []
        for _ in 0..<batchSize {
            let password = config.mode == .random ? generateRandomPassword() : generatePassphrase()
            let bits = currentEntropy
            results.append(PasswordForgeEntry(
                password: password,
                entropy: bits,
                strength: PasswordForgeStrength.from(entropy: bits),
                mode: config.mode,
                length: password.count,
                note: "批量"
            ))
        }
        batchResults = results
        totalGenerated += results.count
        UserDefaults.standard.set(try? JSONEncoder().encode(totalGenerated), forKey: kTotal)
        persistBatch()
        showToast("已批量生成 \(results.count) 条")
    }

    // MARK: - 历史管理

    private func insertEntry(_ entry: PasswordForgeEntry) {
        history.insert(entry, at: 0)
        if history.count > maxHistoryCount {
            history = Array(history.prefix(maxHistoryCount))
        }
        persistHistory()
    }

    func copyToPasteboard(_ text: String) {
        UIPasteboard.general.string = text
        showToast("已复制到剪贴板")
    }

    func toggleFavorite(id: UUID) {
        guard let index = history.firstIndex(where: { $0.id == id }) else { return }
        history[index].isFavorite.toggle()
        persistHistory()
    }

    func updateNote(id: UUID, note: String) {
        guard let index = history.firstIndex(where: { $0.id == id }) else { return }
        history[index].note = String(note.prefix(40))
        persistHistory()
    }

    func deleteEntry(id: UUID) {
        history.removeAll { $0.id == id }
        persistHistory()
        showToast("已删除该条记录")
    }

    func duplicateEntry(id: UUID) {
        guard let source = history.first(where: { $0.id == id }) else { return }
        var copy = source
        copy.id = UUID()
        copy.createdAt = Date()
        copy.note = source.note + " 副本"
        insertEntry(copy)
        showToast("已复制为新记录")
    }

    func clearHistory() {
        history.removeAll()
        persistHistory()
        showToast("历史记录已清空")
    }

    func clearBatch() {
        batchResults.removeAll()
        persistBatch()
    }

    /// 将批量结果中的某条收藏进历史
    func keepBatchEntry(_ entry: PasswordForgeEntry) {
        var copy = entry
        copy.id = UUID()
        copy.note = "收藏"
        insertEntry(copy)
        showToast("已存入历史")
    }

    // MARK: - 统计

    var favoriteCount: Int { history.filter { $0.isFavorite }.count }

    var averageEntropy: Double {
        guard !history.isEmpty else { return 0 }
        return history.reduce(0) { $0 + $1.entropy } / Double(history.count)
    }

    // MARK: - Toast

    func showToast(_ message: String) {
        toastMessage = message
        UserDefaults.standard.set(message, forKey: kToast)
    }

    func clearToast() {
        toastMessage = ""
        UserDefaults.standard.set("", forKey: kToast)
    }

    // MARK: - 本地加密（AES-GCM，密钥持久化）

    /// 机器密钥：首次随机生成，之后从 UserDefaults 恢复。
    /// CryptoKit SymmetricKey 没有 rawRepresentation，必须用 withUnsafeBytes 取字节。
    private var machineKey: SymmetricKey {
        if let data = UserDefaults.standard.data(forKey: kKey),
           let restored = try? SymmetricKey(data: data) {
            return restored
        }
        let fresh = SymmetricKey(size: .bits256)
        UserDefaults.standard.set(fresh.withUnsafeBytes { Data($0) }, forKey: kKey)
        return fresh
    }

    private func seal(_ plain: String) -> String? {
        guard let data = plain.data(using: .utf8),
              let box = try? AES.GCM.seal(data, using: machineKey),
              let combined = box.combined else { return nil }
        return combined.base64EncodedString()
    }

    private func unseal(_ encoded: String) -> String? {
        guard let data = Data(base64Encoded: encoded),
              let box = try? AES.GCM.SealedBox(combined: data),
              let plain = try? AES.GCM.open(box, using: machineKey) else { return nil }
        return String(data: plain, encoding: .utf8)
    }

    // MARK: - 持久化

    private func persistConfig() {
        UserDefaults.standard.set(try? JSONEncoder().encode(config), forKey: kConfig)
    }

    private func persistHistory() {
        let stored: [PasswordForgeEntry]
        if encryptionEnabled {
            stored = history.map { entry in
                var copy = entry
                if let sealed = seal(entry.password) { copy.password = sealed }
                return copy
            }
        } else {
            stored = history
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(stored), forKey: kHistory)
        UserDefaults.standard.set(encryptionEnabled, forKey: kHistoryEncrypted)
    }

    private func persistBatch() {
        UserDefaults.standard.set(try? JSONEncoder().encode(batchResults), forKey: kBatch)
    }
}

// MARK: - 开关枚举

enum PasswordForgeToggle: String, CaseIterable, Identifiable, Hashable {
    case uppercase
    case lowercase
    case digits
    case symbols
    case ambiguous
    case requireEach
    case randomSeparator
    case capitalize
    case wordDigit

    var id: String { rawValue }
}

// MARK: - UserDefaults JSON 便捷读写

private extension UserDefaults {
    func loadJSON<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
