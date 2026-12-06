import Foundation
import LocalAuthentication

// App 启动锁：Face ID / Touch ID，失败可回退设备密码
@MainActor
final class LockService: ObservableObject {
    static let shared = LockService()

    @Published var isUnlocked = false
    @Published var lockEnabled: Bool {
        didSet { UserDefaults.standard.set(lockEnabled, forKey: "dsh_lock_enabled") }
    }
    @Published var autoLockMinutes: Int {
        didSet { UserDefaults.standard.set(autoLockMinutes, forKey: "dsh_lock_minutes") }
    }

    private var lastBackgroundDate: Date?
    private let context = LAContext()

    init() {
        lockEnabled = UserDefaults.standard.bool(forKey: "dsh_lock_enabled")
        autoLockMinutes = UserDefaults.standard.object(forKey: "dsh_lock_minutes") as? Int ?? 0
    }

    // 设备是否支持生物识别
    var biometryType: LABiometryType {
        var err: NSError?
        context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
        return context.biometryType
    }
    var biometryLabel: String {
        switch biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "设备密码"
        }
    }

    // 尝试解锁
    func unlock() async -> Bool {
        guard lockEnabled else { isUnlocked = true; return true }
        let ctx = LAContext()
        ctx.localizedReason = "解锁 DSH Mobile，保护你的对话隐私"
        ctx.localizedFallbackTitle = "使用密码"
        do {
            let ok = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "解锁 DSH Mobile")
            isUnlocked = ok
            return ok
        } catch {
            isUnlocked = false
            return false
        }
    }

    // 进入后台：记录时间；按需锁屏
    func appDidEnterBackground() { lastBackgroundDate = Date() }
    func appWillEnterForeground() {
        guard lockEnabled else { return }
        if autoLockMinutes > 0, let last = lastBackgroundDate {
            let elapsed = Date().timeIntervalSince(last)
            if elapsed < Double(autoLockMinutes) * 60 { return } // 短时间内不重复锁
        }
        isUnlocked = false
    }
}
