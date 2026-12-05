import SwiftUI

@main
struct DSHMobileApp: App {
    @StateObject private var vm = ChatViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vm)
                .onAppear {
                    // 预加载 Python 运行时（首次约 10MB，之后走缓存）
                    _ = PythonSandboxService.shared
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        // 回到前台：续跑 + 重连 + 保活
                        vm.resumeIfNeeded()
                        if vm.settings.keepAlive { KeepAliveService.shared.start() }
                    } else if phase == .background {
                        KeepAliveService.shared.scheduleBackground()
                    }
                }
        }
    }
}
