import Foundation
import SwiftUI
import UIKit

// MARK: - 自动锁屏增强：前台闲置超时 + 后台模糊快照
// 与既有 LockService 协同：LockService 只管「回前台」判断，这里补「前台闲置」与「切后台瞬间遮挡」。
@MainActor
final class IdleLockService: ObservableObject {
    static let shared = IdleLockService()

    @Published var idleTimeoutMinutes: Int {
        didSet { UserDefaults.standard.set(idleTimeoutMinutes, forKey: "dsh_idle_timeout") }
    }
    @Published private(set) var lastInteraction = Date()

    private var timer: Timer?
    private init() {
        idleTimeoutMinutes = UserDefaults.standard.object(forKey: "dsh_idle_timeout") as? Int ?? 5
    }

    func start() {
        stop()
        guard idleTimeoutMinutes > 0 else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.checkIdle() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 在触摸/键盘事件处调用，重置闲置计时
    func noteInteraction() { lastInteraction = Date() }

    func checkIdle() {
        guard idleTimeoutMinutes > 0 else { return }
        guard Date().timeIntervalSince(lastInteraction) >= Double(idleTimeoutMinutes) * 60 else { return }
        let lock = LockService.shared
        if lock.lockEnabled && lock.isUnlocked { lock.isUnlocked = false }
        noteInteraction()
    }
}

// MARK: - App Switcher 防偷看
// 在 willResignActive（比 scenePhase=.background 更早）盖系统材质模糊，回到前台移除。
struct PrivacyShieldModifier: ViewModifier {
    var enabled: Bool = true
    @State private var shielded = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if enabled && shielded {
                    BlurCoverView().ignoresSafeArea()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                if enabled { shielded = true }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                shielded = false
            }
    }
}

private struct BlurCoverView: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let container = UIView(frame: .zero)
        container.backgroundColor = .black.withAlphaComponent(0.25)
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        blur.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(blur)
        NSLayoutConstraint.activate([
            blur.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            blur.topAnchor.constraint(equalTo: container.topAnchor),
            blur.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

extension View {
    /// 在 ContentView 根节点调用即可全局生效；sheet 内的调用只覆盖该 sheet。
    func privacyShield(enabled: Bool = true) -> some View {
        modifier(PrivacyShieldModifier(enabled: enabled))
    }
}
