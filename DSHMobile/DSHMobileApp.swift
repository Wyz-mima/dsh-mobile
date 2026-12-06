import SwiftUI

@main
struct DSHMobileApp: App {
    @StateObject private var vm = ChatViewModel()
    @StateObject private var lock = LockService.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // 必须最早安装：预热 UserDefaults 快照缓冲 + 注册信号捕获
        CrashGuard.install()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vm)
                .environmentObject(lock)
                .onAppear {
                    // 预加载 Python 运行时（首次约 10MB，之后走缓存）
                    _ = PythonSandboxService.shared
                    // 启动 30s 原子状态快照（崩溃恢复）
                    StateSnapshotStore.shared.start(vm: vm)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        // 回到前台：续跑 + 重连 + 保活（刷新音频会话）
                        vm.resumeIfNeeded()
                        if vm.settings.keepAlive {
                            KeepAliveService.shared.start()
                            KeepAliveService.shared.refresh()
                        }
                    } else if phase == .background {
                        // 切后台：立刻申请执行时间 + 提交后台任务
                        if vm.settings.keepAlive { KeepAliveService.shared.start() }
                        KeepAliveService.shared.scheduleBackground()
                    }
                }
        }
    }
}
