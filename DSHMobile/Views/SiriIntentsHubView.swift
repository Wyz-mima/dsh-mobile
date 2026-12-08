//
//  SiriIntentsHubView.swift
//  DSHMobile — Siri / App Intents 深度联动（第四轮研究源码）
//
//  纯 SwiftUI 接入层：NavigationStack + 完成按钮 + @Environment(\.dismiss)，
//  可独立 .sheet 呈现。不依赖 AppIntents，也不依赖任何业务模块。
//  业务调用通过 SiriIntentBridge 的闭包注入，默认返回本地示例数据。
//  编译约束：iOS 17+ / Swift 5.9 / 仅系统框架 / 不使用 iOS 26 API。
//

import SwiftUI
import UIKit
import Intents

// MARK: - 一、可注入调用桥

/// 工程接入时只需替换闭包即可对接真实业务；默认实现自包含、可编译、可演示。
final class SiriIntentBridge {
    static let shared = SiriIntentBridge()

    var sendMessage: (String) -> String = { $0.isEmpty ? "已发送一条空白消息（示例）" : "已发送消息：\($0)" }
    var switchPersona: (String) -> String = { $0.isEmpty ? "已切换到默认助手（示例）" : "已切换到角色：\($0)" }
    var queryKnowledge: (String) -> String = { $0.isEmpty ? "知识库示例：请输入关键词后重试。" : "知识库中与“\($0)”相关的条目：2 条（示例数据）。" }
    var newSession: (String) -> String = { $0.isEmpty ? "已新建空白对话（示例）" : "已新建对话，首问：\($0)" }

    let personas = ["通用助手", "编程专家", "写作润色", "翻译官"]
    let knowledgeHints = ["项目架构", "SwiftUI 布局", "网络层设计", "测试策略"]

    /// 供测试面板统一分发；intents 文件直接调用对应闭包。
    func invoke(actionID: String, input: String) -> String {
        switch actionID {
        case "send": return sendMessage(input)
        case "persona": return switchPersona(input)
        case "knowledge": return queryKnowledge(input)
        case "new": return newSession(input)
        default: return "未识别的动作（示例）"
        }
    }

    private init() {}
}

// MARK: - 二、数据模型

struct SiriIntentAction: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let tint: Color

    static let all: [SiriIntentAction] = [
        .init(id: "send", title: "发送消息", detail: "向当前会话发送一条消息", symbol: "paperplane.fill", tint: .blue),
        .init(id: "persona", title: "切换角色", detail: "切换当前使用的 AI 角色", symbol: "person.crop.circle.badge.checkmark", tint: .purple),
        .init(id: "knowledge", title: "查询知识库", detail: "在本地知识库中检索关键词", symbol: "books.vertical", tint: .green),
        .init(id: "new", title: "新建对话", detail: "新建对话并可指定开场问题", symbol: "plus.bubble", tint: .orange)
    ]
}

struct SiriIntentPhrase: Identifiable, Hashable {
    let id: String
    let actionTitle: String
    var text: String
    var enabled: Bool

    static let defaults: [SiriIntentPhrase] = [
        .init(id: "p1", actionTitle: "发送消息", text: "用 DSH Mobile 发送消息", enabled: true),
        .init(id: "p2", actionTitle: "发送消息", text: "发一条消息给当前会话", enabled: true),
        .init(id: "p3", actionTitle: "切换角色", text: "用 DSH Mobile 切换角色", enabled: true),
        .init(id: "p4", actionTitle: "查询知识库", text: "用 DSH Mobile 查询知识库", enabled: true),
        .init(id: "p5", actionTitle: "新建对话", text: "用 DSH Mobile 新建对话", enabled: false)
    ]
}

struct SiriIntentRunRecord: Identifiable, Hashable {
    let id = UUID()
    let action: String
    let input: String
    let output: String
}

// MARK: - 三、主视图

struct SiriIntentsHubView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var phrases = SiriIntentPhrase.defaults
    @State private var selectedAction = "send"
    @State private var testInput = "帮我梳理今天的任务"
    @State private var records: [SiriIntentRunRecord] = []
    @State private var isRunning = false
    @State private var siriStatus = "检查中…"

    private let actions = SiriIntentAction.all

    var body: some View {
        NavigationStack {
            List {
                overviewSection
                actionsSection
                phrasesSection
                permissionSection
                testSection
                guideSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Siri 与快捷指令")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear(perform: refreshSiriStatus)
        }
    }

    private var overviewSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(.white)
                        .background(
                            LinearGradient(colors: [.blue, .purple],
                                           startPoint: .topLeading,
                                           endPoint: .bottomTrailing),
                            in: Circle()
                        )
                    VStack(alignment: .leading, spacing: 4) {
                        Text("用语音驱动 DSH Mobile")
                            .font(.headline)
                        Text("无需打开 App，即可发送消息、切换角色、检索知识库。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 14) {
                    Label("\(actions.count) 个动作", systemImage: "bolt.fill")
                    Label("\(phrases.filter { $0.enabled }.count) 条短语", systemImage: "text.bubble")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        }
    }

    private var actionsSection: some View {
        Section {
            ForEach(actions) { action in
                Button { select(action) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: action.symbol)
                            .foregroundStyle(action.tint)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(action.title).font(.subheadline.weight(.semibold))
                            Text(action.detail).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if selectedAction == action.id {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("可被调用的动作")
        } footer: {
            Text("点选动作后，可在下方“测试运行”面板中立即试运行。")
        }
    }

    private var phrasesSection: some View {
        Section {
            ForEach($phrases) { $phrase in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        TextField("输入 Siri 短语", text: $phrase.text)
                            .textFieldStyle(.roundedBorder)
                        Toggle("启用", isOn: $phrase.enabled)
                            .labelsHidden()
                    }
                    Text(phrase.actionTitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .animation(.easeInOut(duration: 0.2), value: phrase.enabled)
            }
            Button { restorePhrases() } label: {
                Label("恢复推荐短语", systemImage: "arrow.counterclockwise")
            }
        } header: {
            Text("短语配置")
        } footer: {
            Text("此处修改即时影响测试面板；系统级 Siri 短语由 AppShortcutsProvider 在编译时静态注册，见 SiriIntentDefinitions.swift。")
        }
    }

    private var permissionSection: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: siriStatus.hasPrefix("已授权") ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(siriStatus.hasPrefix("已授权") ? .green : .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Siri 授权状态").font(.subheadline)
                    Text(siriStatus).font(.caption).foregroundStyle(.secondary)
                }
            }
            Button { requestSiri() } label: {
                Label("请求 Siri 授权", systemImage: "hand.raised.fill")
            }
            Button { openSettings() } label: {
                Label("打开系统设置", systemImage: "gearshape")
            }
        } header: {
            Text("权限引导")
        } footer: {
            Text("快捷指令本身无需额外权限。若 Siri 被关闭，请在“设置 > Apple 智能与 Siri”中重新开启。")
        }
    }

    private var testSection: some View {
        Section {
            Picker("目标动作", selection: $selectedAction) {
                ForEach(actions) { action in
                    Text(action.title).tag(action.id)
                }
            }
            TextField("输入内容", text: $testInput, axis: .vertical)
                .lineLimit(2...4)
            HStack {
                Button { runTest() } label: {
                    Label(isRunning ? "运行中…" : "运行测试", systemImage: "play.circle.fill")
                }
                .disabled(isRunning || testInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button { clearRecords() } label: {
                    Label("清空", systemImage: "trash")
                }
                .disabled(records.isEmpty)
            }
            if !records.isEmpty {
                ForEach(records.prefix(3)) { record in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(record.action).font(.caption.weight(.semibold))
                            Spacer()
                            Text("输入：\(record.input)").font(.caption2).foregroundStyle(.secondary)
                        }
                        Text(record.output).font(.caption)
                    }
                    .padding(.vertical, 2)
                }
            }
        } header: {
            Text("测试运行")
        } footer: {
            Text("使用本地示例数据模拟 Siri 调用，接入真实业务后同样适用。")
        }
    }

    private var guideSection: some View {
        Section("使用说明") {
            guideRow("1", "唤醒 Siri", "说出“用 DSH Mobile 发送消息”，系统再询问消息内容。")
            guideRow("2", "快捷指令 App", "在“快捷指令 > App 建议”中找到已注册的 4 个动作。")
            guideRow("3", "自定义短语", "上方编辑并勾选启用；系统短语需改定义文件后重新编译。")
            guideRow("4", "接入真实业务", "在 SiriIntentBridge.shared 注入闭包，替换示例返回。")
        }
    }

    private func guideRow(_ index: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(index)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Color.blue, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium))
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 交互

    private func select(_ action: SiriIntentAction) {
        withAnimation(.easeInOut(duration: 0.2)) { selectedAction = action.id }
    }

    private func restorePhrases() {
        withAnimation { phrases = SiriIntentPhrase.defaults }
    }

    private func clearRecords() {
        withAnimation { records.removeAll() }
    }

    private func runTest() {
        let input = testInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        isRunning = true
        let actionID = selectedAction
        Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            let output = SiriIntentBridge.shared.invoke(actionID: actionID, input: input)
            let title = actions.first { $0.id == actionID }?.title ?? "未知动作"
            let record = SiriIntentRunRecord(action: title, input: input, output: output)
            await MainActor.run {
                withAnimation { records.insert(record, at: 0) }
                isRunning = false
            }
        }
    }

    // MARK: 权限

    private func statusText(_ status: INSiriAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "已授权，可直接用 Siri 唤起"
        case .denied: return "已拒绝，需在系统设置中开启"
        case .restricted: return "受限制（屏幕使用时间等）"
        case .notDetermined: return "尚未请求授权"
        @unknown default: return "未知状态"
        }
    }

    private func refreshSiriStatus() {
        siriStatus = statusText(INPreferences.siriAuthorizationStatus())
    }

    private func requestSiri() {
        INPreferences.requestSiriAuthorization { status in
            DispatchQueue.main.async {
                self.siriStatus = statusText(status)
            }
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}
