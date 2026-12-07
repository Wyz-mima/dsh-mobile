//
//  AppleEcosystemViews.swift
//  DSHMobile — 苹果生态深度功能（第二轮）：SwiftUI 接入层
//
//  提供：
//    - SessionShareSheet / SessionExportButton：系统分享面板与"导出会话"按钮
//    - NativeDeepLinkReceiver：深链处理视图修饰器（onOpenURL / 通知 / 回前台统一 drain）
//    - DeepLinkStatusBanner：处理后的轻量状态提示
//    - SessionSpotlightSync：启动 / 回前台重建索引，并处理 Spotlight 点击跳转
//    - AppleEcosystemHubView：可放进 FeaturesHubView 的聚合管理页
//
//  编译约束：iOS 17 / Swift 5.9 / 仅系统框架；视图拆成小函数，避免类型检查超时。
//

import SwiftUI
import CoreSpotlight
import UIKit

// MARK: - 一、系统分享面板

/// 包装 UIActivityViewController，同时携带 .md 与 .pdf，系统按目标类型挑选。
struct SessionShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        // iPad 保险：popover 必须有锚点，否则某些呈现方式下会崩溃。
        guard let popover = uiViewController.popoverPresentationController else { return }
        popover.sourceView = uiViewController.view
        popover.sourceRect = CGRect(
            x: uiViewController.view.bounds.midX,
            y: uiViewController.view.bounds.midY,
            width: 1, height: 1
        )
    }
}

/// 可复用"导出会话"按钮：放到会话列表 swipeActions 或聊天页 toolbar 均可。
struct SessionExportButton: View {
    let session: ChatSession
    var label: String = "导出会话"
    @State private var shareItems: [Any]?

    var body: some View {
        Button { export() } label: {
            Label(label, systemImage: "square.and.arrow.up")
        }
        // [Any] 不提供 Identifiable，不能用 .sheet(item:)，用 Binding 手动驱动。
        .sheet(isPresented: Binding(
            get: { shareItems != nil },
            set: { presented in if !presented { shareItems = nil } }
        )) {
            if let items = shareItems {
                SessionShareSheet(items: items)
            }
        }
    }

    @MainActor
    private func export() {
        guard let files = SessionExporter.exportFiles(for: session) else { return }
        shareItems = [files.markdown, files.pdf] as [Any]
    }
}

// MARK: - 二、深链处理视图

/// 处理完成后的轻量提示条，2.5 秒后自动消失。
struct DeepLinkStatusBanner: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.top, 8)
    }
}

/// 深链处理修饰器：一行接入，自动处理 onOpenURL、内部通知、回前台与首次出现。
/// 同时把动作结果作用到传入的 ChatViewModel，并在顶部显示状态提示。
struct NativeDeepLinkReceiver: ViewModifier {
    @ObservedObject var vm: ChatViewModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var status = ""

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                _ = DeepLinkHandler.handle(url)
                drain()
            }
            .onReceive(NotificationCenter.default.publisher(for: .dshDeepLinkSubmitted)) { _ in
                drain()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { drain() }
            }
            .onAppear { drain() }
            .overlay(alignment: .top) {
                if !status.isEmpty {
                    DeepLinkStatusBanner(text: status)
                }
            }
            .task(id: status) {
                guard !status.isEmpty else { return }
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                status = ""
            }
    }

    @MainActor
    private func drain() {
        let requests = DeepLinkStore.shared.drain()
        guard !requests.isEmpty else { return }

        var notes: [String] = []
        for request in requests {
            switch request.action {
            case .openSession(let id):
                notes.append(applyOpen(id: id))
            case .newSession(let text):
                notes.append(applyNew(text: text))
            case .ask(let text):
                vm.enqueue(text)
                notes.append("已加入提问队列")
            }
        }
        status = notes.joined(separator: " · ")
    }

    @MainActor
    private func applyOpen(id: UUID) -> String {
        guard vm.sessions.contains(where: { $0.id == id }) else {
            return "目标会话已不存在"
        }
        vm.currentID = id
        return "已打开会话"
    }

    @MainActor
    private func applyNew(text: String?) -> String {
        vm.newSession()
        if let text, !text.isEmpty {
            vm.enqueue(text)
        }
        return "已新建对话"
    }
}

/// 深链演示 / 调试视图：直接调用系统 open(_:) 发出深链，用于验证 Info.plist 注册是否生效。
/// 真正的"处理"由 NativeDeepLinkReceiver 完成；此视图只是可放进聚合中心的入口。
struct DeepLinkHandlingView: View {
    @EnvironmentObject private var vm: ChatViewModel
    @State private var question = "你好，DSH"

    var body: some View {
        List {
            Section("发起深链") {
                TextField("提问内容", text: $question)
                Button(action: openCurrentSession) {
                    Label("深链打开当前会话", systemImage: "link")
                }
                Button(action: openNewSession) {
                    Label("深链新建对话并提问", systemImage: "plus.bubble")
                }
                Button(action: openAsk) {
                    Label("深链在当前会话提问", systemImage: "bubble.left.and.bubble.right")
                }
            }
            Section("支持的格式") {
                Text("dshmobile://session?id=UUID")
                Text("dshmobile://session/UUID")
                Text("dshmobile://new?q=文本")
                Text("dshmobile://ask?q=文本")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .navigationTitle("深链处理")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func openCurrentSession() {
        open(DeepLinkParser.makeOpenURL(sessionID: vm.currentID))
    }

    private func openNewSession() {
        open(DeepLinkParser.makeNewURL(text: question))
    }

    private func openAsk() {
        open(DeepLinkParser.makeAskURL(text: question))
    }

    @MainActor
    private func open(_ url: URL?) {
        guard let url else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}

// MARK: - 三、Spotlight 同步修饰器

/// 启动 / 回前台时重建索引；点击聚焦结果时切换到对应会话。
/// 索引点击与 URL 深链互不冲突：前者走 onContinueUserActivity，后者走 onOpenURL。
struct SessionSpotlightSync: ViewModifier {
    @ObservedObject var vm: ChatViewModel
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onAppear { rebuild() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { rebuild() }
            }
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                guard let id = SessionSpotlightIndexer.sessionID(from: activity),
                      vm.sessions.contains(where: { $0.id == id }) else { return }
                vm.currentID = id
            }
    }

    @MainActor
    private func rebuild() {
        let sessions = vm.sessions
        // completion 由 indexer 内部 DispatchQueue.main.async 切回主线程，
        // 这里只做简单提示，不触碰复杂状态。
        SessionSpotlightIndexer.rebuildIndex(sessions: sessions) { result in
            if !result.succeeded {
                print("[Spotlight] 重建索引失败，会话数 \(result.count)")
            }
        }
    }
}

// MARK: - 四、聚合管理页（可挂进 FeaturesHubView）

/// 三项能力的集中入口。视图按 Section 拆成小属性，降低 SwiftUI 类型检查压力。
struct AppleEcosystemHubView: View {
    @EnvironmentObject private var vm: ChatViewModel
    @State private var indexNote = "尚未重建索引"
    @State private var showDeepLinkDemo = false

    var body: some View {
        NavigationStack {
            List {
                spotlightSection
                exportSection
                deepLinkSection
            }
            .navigationTitle("苹果生态")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showDeepLinkDemo) {
                NavigationStack { DeepLinkHandlingView() }
            }
        }
    }

    private var spotlightSection: some View {
        Section("聚焦搜索") {
            Button { rebuildIndex() } label: {
                Label("重建会话索引", systemImage: "spotlight")
            }
            Button(role: .destructive) { clearIndex() } label: {
                Label("清空本 App 索引", systemImage: "trash")
            }
            Text(indexNote)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var exportSection: some View {
        Section("导出当前会话") {
            SessionExportButton(session: vm.current, label: "导出 \(vm.current.title)")
            Text("同时导出 .md 与 .pdf，通过系统分享面板发送。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var deepLinkSection: some View {
        Section("URL Scheme 深链") {
            Button { showDeepLinkDemo = true } label: {
                Label("打开深链处理视图", systemImage: "link.circle")
            }
            Text("需在 Info.plist 注册 dshmobile scheme 后生效。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    @MainActor
    private func rebuildIndex() {
        let sessions = vm.sessions
        SessionSpotlightIndexer.rebuildIndex(sessions: sessions) { result in
            indexNote = result.succeeded ? "已索引 \(result.count) 个会话" : "索引失败"
        }
    }

    @MainActor
    private func clearIndex() {
        SessionSpotlightIndexer.removeAll { result in
            indexNote = result.succeeded ? "已清空索引" : "清空失败"
        }
    }
}

// MARK: - 五、一行接入

extension View {
    /// 在 DSHMobileApp 的 ContentView 后追加：
    /// .dshNativeDeepLink(vm: vm)
    func dshNativeDeepLink(vm: ChatViewModel) -> some View {
        modifier(NativeDeepLinkReceiver(vm: vm))
    }

    /// 在深链修饰器之后再追加：
    /// .dshSessionSpotlightSync(vm: vm)
    func dshSessionSpotlightSync(vm: ChatViewModel) -> some View {
        modifier(SessionSpotlightSync(vm: vm))
    }
}
