import Foundation
import CoreGraphics
import SwiftUI

enum GesturePatternLabMode: String, CaseIterable, Identifiable {
    case setup, verify
    var id: String { rawValue }
    var label: String {
        switch self { case .setup: return "设置手势"; case .verify: return "验证手势" }
    }
}

enum GesturePatternLabFeedback: String {
    case idle, info, success, error
    var iconName: String {
        switch self {
        case .idle: return "hand.draw"
        case .info: return "info.circle"
        case .success: return "checkmark.circle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }
    var color: Color {
        switch self {
        case .idle: return .secondary
        case .info: return .blue
        case .success: return .green
        case .error: return .red
        }
    }
}

enum GesturePatternLabStrength: String {
    case weak, fair, strong, excellent
    var label: String {
        switch self {
        case .weak: return "弱"; case .fair: return "一般"
        case .strong: return "强"; case .excellent: return "极强"
        }
    }
    var color: Color {
        switch self {
        case .weak: return .red; case .fair: return .orange
        case .strong: return .green; case .excellent: return .teal
        }
    }
}

struct GesturePatternLabSettings: Codable {
    var minLength: Int
    var maxAttempts: Int
    var showNumbers: Bool
}
struct GesturePatternLabSecret: Codable {
    var digest: String
    var salt: String
    var createdAt: TimeInterval
}
struct GesturePatternLabStats: Codable {
    var totalAttempts: Int
    var successCount: Int
    var failureCount: Int
}

final class GesturePatternLabCore: ObservableObject {
    @Published var mode: GesturePatternLabMode = .setup
    @Published var pathIndices: [Int] = []
    @Published var strengthScore: Int = 0
    @Published var strengthLevel: GesturePatternLabStrength = .weak
    @Published var feedback: GesturePatternLabFeedback = .idle
    @Published var feedbackMessage: String = "在九宫格上按住并拖过节点，即可绘制手势。"
    @Published var minLength: Int = 4
    @Published var maxAttempts: Int = 5
    @Published var showNumbers: Bool = true
    @Published var failedAttempts: Int = 0
    @Published var isLockedOut: Bool = false
    @Published var hasStoredPattern: Bool = false
    @Published var isConfirmingSetup: Bool = false
    @Published var stats = GesturePatternLabStats(totalAttempts: 0, successCount: 0, failureCount: 0)

    private var secret: GesturePatternLabSecret?
    private var setupDraft: [Int] = []
    private let defaultSalt = "GesturePatternLab.v1.salt"
    private let defaults = UserDefaults.standard
    private let settingsKey = "GesturePatternLab.settings.v1"
    private let secretKey = "GesturePatternLab.secret.v1"
    private let statsKey = "GesturePatternLab.stats.v1"

    init() {
        loadSettings(); loadSecret(); loadStats()
        setFeedback(
            .info,
            hasStoredPattern ? "已存在本地手势，可切换到「验证手势」测试。" : "绘制手势设置密码，需连续两次一致。"
        )
    }

    func nodePoint(_ index: Int, size: CGSize) -> CGPoint {
        let i = max(0, min(8, index))
        let w = max(1, size.width), h = max(1, size.height)
        let insetX = w * 0.18, insetY = h * 0.16
        return CGPoint(x: insetX + (w - insetX * 2) * CGFloat(i % 3) / 2.0,
                       y: insetY + (h - insetY * 2) * CGFloat(i / 3) / 2.0)
    }

    func nodeHitRadius(size: CGSize) -> CGFloat { return max(22, min(size.width, size.height) * 0.075) }

    func hitTest(point: CGPoint, size: CGSize) -> Int? {
        let radius = nodeHitRadius(size: size)
        var best: Int? = nil, bestDistance: CGFloat = .greatestFiniteMagnitude
        for i in 0..<9 {
            let p = nodePoint(i, size: size)
            let d = hypot(point.x - p.x, point.y - p.y)
            if d <= radius && d < bestDistance { bestDistance = d; best = i }
        }
        return best
    }

    func clearPath() { pathIndices = []; refreshStrength(for: []) }

    func addNode(_ index: Int) {
        guard index >= 0, index < 9, !pathIndices.contains(index) else { return }
        var arr = pathIndices
        if let last = arr.last, let mid = intermediate(from: last, to: index), !arr.contains(mid) {
            arr.append(mid)
        }
        arr.append(index)
        pathIndices = arr
        refreshStrength(for: arr)
    }

    private func refreshStrength(for path: [Int]) {
        let result = strength(for: path)
        strengthScore = result.score; strengthLevel = result.level
    }

    /// 标准九宫格规则：跨越直线时自动补上中间节点。
    func intermediate(from a: Int, to b: Int) -> Int? {
        let ar = a / 3, ac = a % 3, br = b / 3, bc = b % 3
        if ar == br, abs(ac - bc) == 2 { return ar * 3 + 1 }
        if ac == bc, abs(ar - br) == 2 { return 3 + ac }
        if abs(ar - br) == 2, abs(ac - bc) == 2 { return 4 }
        return nil
    }

    func strength(for path: [Int]) -> (score: Int, level: GesturePatternLabStrength) {
        guard !path.isEmpty else { return (0, .weak) }
        var rows = Set<Int>()
        var cols = Set<Int>()
        var turns = 0
        if path.count >= 2 {
            for i in 1..<path.count {
                let a = path[i - 1], b = path[i]
                rows.insert(a / 3); cols.insert(a % 3)
                if i >= 2 {
                    let prev = path[i - 2]
                    if (a / 3 - prev / 3, a % 3 - prev % 3) != (b / 3 - a / 3, b % 3 - a % 3) {
                        turns += 1
                    }
                }
            }
            if let last = path.last { rows.insert(last / 3); cols.insert(last % 3) }
        }
        let total = min(100, min(50, path.count * 7) + min(25, (rows.count + cols.count) * 4)
            + min(20, turns * 5) + (path.contains(4) ? 5 : 0))
        let level: GesturePatternLabStrength =
            total < 35 ? .weak : (total < 60 ? .fair : (total < 85 ? .strong : .excellent))
        return (total, level)
    }

    /// 供 UI 展示的脱敏指纹，不暴露完整哈希。
    var digestPreview: String? {
        guard let sec = secret else { return nil }
        return String(sec.digest.prefix(4)) + "…" + String(sec.digest.suffix(4))
    }

    /// 简易 FNV-1a 哈希，避免引入 CryptoKit。
    private func digest(for path: [Int], salt: String) -> String {
        var hash: UInt64 = 14695981039346656037
        var bytes = Array(salt.utf8)
        bytes.append(contentsOf: path.map { UInt8($0 + 1) })
        for byte in bytes {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        let raw = String(hash, radix: 16)
        return String(repeating: "0", count: max(0, 16 - raw.count)) + raw
    }

    func commitPattern() {
        let path = pathIndices
        guard !path.isEmpty else {
            setFeedback(.idle, "没有绘制任何手势，请从节点开始拖拽。")
            return
        }
        guard path.count >= minLength else {
            setFeedback(.error, "手势太短，至少需要 \(minLength) 个节点。")
            return
        }
        switch mode { case .setup: commitSetup(path); case .verify: commitVerify(path) }
    }

    private func commitSetup(_ path: [Int]) {
        if !isConfirmingSetup {
            setupDraft = path
            isConfirmingSetup = true
            setFeedback(.info, "已记录第一个手势，请再画一次完成确认。")
            return
        }
        guard path == setupDraft else {
            setupDraft = []; isConfirmingSetup = false
            setFeedback(.error, "两次手势不一致，请重新设置。")
            return
        }
        let salt = defaultSalt
        let sec = GesturePatternLabSecret(digest: digest(for: path, salt: salt),
                                          salt: salt,
                                          createdAt: Date().timeIntervalSince1970)
        secret = sec
        hasStoredPattern = true
        persistSecret()
        setupDraft = []; isConfirmingSetup = false
        failedAttempts = 0; isLockedOut = false
        setFeedback(.success, "手势密码已保存到本地（仅存储哈希指纹）。")
    }

    private func commitVerify(_ path: [Int]) {
        guard let sec = secret else {
            setFeedback(.error, "尚未设置手势，请先切换到「设置手势」。")
            return
        }
        if isLockedOut {
            setFeedback(.error, "已因失败次数过多锁定，请点击「解除锁定」。")
            return
        }
        var s = stats
        s.totalAttempts += 1
        if digest(for: path, salt: sec.salt) == sec.digest {
            s.successCount += 1; stats = s; persistStats()
            failedAttempts = 0; isLockedOut = false
            setFeedback(.success, "验证成功，手势匹配。")
        } else {
            s.failureCount += 1; stats = s; persistStats()
            let attempts = failedAttempts + 1
            failedAttempts = attempts
            if attempts >= maxAttempts {
                isLockedOut = true
                setFeedback(.error, "验证失败，已达最大次数，已锁定。")
            } else {
                setFeedback(.error, "验证失败，还可尝试 \(maxAttempts - attempts) 次。")
            }
        }
    }

    func switchMode(_ newMode: GesturePatternLabMode) {
        mode = newMode
        setupDraft = []; isConfirmingSetup = false
        clearPath()
        if newMode == .verify {
            setFeedback(hasStoredPattern ? .info : .error, hasStoredPattern ? "请绘制手势进行验证。" : "尚未设置手势，请先设置。")
        } else {
            setFeedback(.info, "绘制手势设置密码，需连续两次一致。")
        }
    }

    func resetLockout() {
        failedAttempts = 0; isLockedOut = false
        setFeedback(.info, "已解除锁定，可继续验证。")
    }

    func clearStoredPattern() {
        secret = nil; hasStoredPattern = false
        setupDraft = []; isConfirmingSetup = false
        failedAttempts = 0; isLockedOut = false
        clearPath()
        defaults.removeObject(forKey: secretKey)
        setFeedback(.info, "本地手势已清除。")
    }

    func resetStats() {
        stats = GesturePatternLabStats(totalAttempts: 0, successCount: 0, failureCount: 0); persistStats()
    }

    private func setFeedback(_ kind: GesturePatternLabFeedback, _ message: String) {
        feedback = kind; feedbackMessage = message
    }

    func saveSettings() {
        let s = GesturePatternLabSettings(minLength: minLength, maxAttempts: maxAttempts, showNumbers: showNumbers)
        if let data = try? JSONEncoder().encode(s) { defaults.set(data, forKey: settingsKey) }
    }

    private func loadSettings() {
        guard let data = defaults.data(forKey: settingsKey), let s = try? JSONDecoder().decode(GesturePatternLabSettings.self, from: data) else { return }
        minLength = max(3, min(9, s.minLength))
        maxAttempts = max(3, min(10, s.maxAttempts))
        showNumbers = s.showNumbers
    }

    private func persistSecret() {
        guard let sec = secret, let data = try? JSONEncoder().encode(sec) else { return }
        defaults.set(data, forKey: secretKey)
    }

    private func loadSecret() {
        guard let data = defaults.data(forKey: secretKey), let sec = try? JSONDecoder().decode(GesturePatternLabSecret.self, from: data) else { return }
        secret = sec
        hasStoredPattern = true
    }

    private func persistStats() {
        guard let data = try? JSONEncoder().encode(stats) else { return }
        defaults.set(data, forKey: statsKey)
    }

    private func loadStats() {
        guard let data = defaults.data(forKey: statsKey), let s = try? JSONDecoder().decode(GesturePatternLabStats.self, from: data) else { return }
        stats = s
    }
}
