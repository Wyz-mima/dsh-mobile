//
//  SuperAgentView.swift
//  DSHMobile · DeepSeek Super-agent 架构界面
//  Swift 5.9 / iOS 17+；仅 SwiftUI + Foundation
//

import SwiftUI

struct SuperAgentView: View {
    @EnvironmentObject private var vm: ChatViewModel
    @StateObject private var engine = SuperAgentEngine()
    @Environment(\.dismiss) private var dismiss

    @State private var goalText = ""
    @State private var selectedChannel: SAChannel = .manual
    @State private var showLog = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 架构说明卡
                    archCard

                    // Router 状态
                    routerCard

                    // 目标输入（人定目标，Router 执行）
                    inputCard

                    // Worker 池
                    workersCard

                    // 任务看板（待验收优先）
                    tasksCard

                    // 事件注入（事件驱动演示）
                    triggerCard

                    // Watchdog 控制
                    watchdogCard
                }
                .padding()
            }
            .navigationTitle("Super-agent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear { injectAI() }
            .sheet(isPresented: $showLog) { logSheet }
        }
    }

    // MARK: 架构说明

    private var archCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("DeepSeek Super-agent 架构", systemImage: "network")
                .font(.headline)
            Text("Router 常驻调度 · Worker 隔离并发 · 事件驱动 · Watchdog 自愈 · 跨会话持久")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                tag("连续", "circle.and.line.horizontal")
                tag("高效", "bolt")
                tag("主动", "eye")
                tag("持久", "infinity")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func tag(_ t: String, _ icon: String) -> some View {
        Label(t, systemImage: icon)
            .font(.caption2).padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.accentColor.opacity(0.12), in: Capsule())
    }

    // MARK: Router

    private var routerCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.title2).foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Router 全局协调节点").font(.subheadline.bold())
                Text(engine.statusText).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(engine.tasks.filter { $0.state == .running }.count) 运行中")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: 目标输入

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("下达目标（你定目标，系统自主调度执行）").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField("例如：审查最近的代码变更并修复潜在缺陷", text: $goalText)
                    .textFieldStyle(.roundedBorder)
                Picker("", selection: $selectedChannel) {
                    ForEach(SAChannel.allCases) { c in Text(c.label).tag(c) }
                }
                .pickerStyle(.menu)
                .frame(width: 90)
                Button {
                    guard !goalText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    engine.submit(title: goalText, channel: selectedChannel)
                    goalText = ""
                } label: {
                    Image(systemName: "paperplane.fill")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Worker 池

    private var workersCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Worker 池（隔离并发）", systemImage: "person.3")
                .font(.subheadline.bold())
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(engine.workers) { w in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Image(systemName: w.icon).foregroundStyle(w.busy ? .orange : .green)
                            Text(w.name).font(.caption.bold())
                            Spacer()
                            if w.busy {
                                ProgressView().scaleEffect(0.6)
                            }
                        }
                        Text(w.role).font(.caption2).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Text("完成 \(w.completedCount)").font(.caption2)
                            if w.subagents > 0 {
                                Text("子代理 \(w.subagents)").font(.caption2).foregroundStyle(.purple)
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: 任务看板

    private var tasksCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("任务看板", systemImage: "list.bullet.rectangle")
                    .font(.subheadline.bold())
                Spacer()
                Text("\(engine.tasks.count) 项").font(.caption2).foregroundStyle(.secondary)
            }
            if engine.tasks.isEmpty {
                Text("暂无任务。输入一个目标，Router 会自动建单分派。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(engine.tasks.prefix(20)) { t in
                    taskRow(t)
                }
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func taskRow(_ t: SATask) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: t.state.icon)
                    .foregroundStyle(stateColor(t.state))
                Text(t.title).font(.caption.bold()).lineLimit(2)
                Spacer()
                Text(t.state.label).font(.caption2).foregroundStyle(.secondary)
            }
            if !t.result.isEmpty {
                Text(t.result).font(.caption2).foregroundStyle(.secondary).lineLimit(3)
            }
            HStack {
                Text(t.channel.icon + " " + t.channel.label).font(.caption2).foregroundStyle(.secondary)
                if t.retryCount > 0 {
                    Text("重启 \(t.retryCount) 次").font(.caption2).foregroundStyle(.orange)
                }
                Spacer()
                if t.state == .needReview {
                    Button("验收") { engine.approve(t.id) }
                        .font(.caption2).buttonStyle(.borderedProminent)
                    Button("归档") { engine.archive(t.id) }
                        .font(.caption2).buttonStyle(.bordered)
                }
                if t.state == .failed {
                    Button("重试") { engine.simulateFailure(t.id); engine.watchdogRecover() }
                        .font(.caption2).buttonStyle(.bordered)
                }
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private func stateColor(_ s: SATaskState) -> Color {
        switch s {
        case .done: return .green
        case .running: return .orange
        case .needReview: return .blue
        case .failed: return .red
        case .archived: return .gray
        case .pending: return .secondary
        }
    }

    // MARK: 事件注入

    private var triggerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("事件驱动（无人 @ 主动识别）", systemImage: "bell.badge")
                .font(.subheadline.bold())
            Toggle("主动监听环境事件", isOn: $engine.autoDetectEnabled)
                .font(.caption)
            HStack(spacing: 8) {
                Button("模拟群聊缺陷报告") {
                    engine.ingest(trigger: SATrigger(
                        channel: .im, text: "刚发现登录页在 iOS 26 上崩溃，需要复现并修复这个 bug",
                        source: "研发群", autoDetected: true))
                }
                .font(.caption2).buttonStyle(.bordered)
                Button("模拟 CI 失败") {
                    engine.ingest(trigger: SATrigger(
                        channel: .github, text: "CI build failed: compile error in module X, 需要审查",
                        source: "dsh-mobile", autoDetected: true))
                }
                .font(.caption2).buttonStyle(.bordered)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Watchdog

    private var watchdogCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Watchdog 自愈（异常自动恢复）", systemImage: "heart.fill")
                .font(.subheadline.bold())
            Toggle("启用 Watchdog", isOn: $engine.watchdogEnabled)
                .font(.caption)
            HStack(spacing: 8) {
                Button("巡检并恢复") { engine.watchdogRecover() }
                    .font(.caption2).buttonStyle(.bordered)
                Button("查看日志") { showLog = true }
                    .font(.caption2).buttonStyle(.bordered)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: 日志

    private var logSheet: some View {
        NavigationStack {
            List {
                ForEach(engine.logs) { e in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: logIcon(e.kind)).foregroundStyle(logColor(e.kind))
                        VStack(alignment: .leading) {
                            Text(e.text).font(.caption)
                            Text(e.at.formatted(date: .omitted, time: .shortened))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("运行日志")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空") { engine.clearLogs() }
                }
            }
        }
    }

    private func logIcon(_ k: String) -> String {
        switch k {
        case "worker": return "gearshape.2"
        case "trigger": return "bell"
        case "watchdog": return "heart"
        default: return "antenna.radiowaves.left.and.right"
        }
    }
    private func logColor(_ k: String) -> Color {
        switch k {
        case "worker": return .blue
        case "trigger": return .purple
        case "watchdog": return .red
        default: return .green
        }
    }

    // MARK: 注入 AI（复用用户配置的主 API）

    private func injectAI() {
        let settings = vm.settings
        let base = settings.baseURL
        let key = settings.apiKey
        let model = settings.model
        let local = settings.useLocalBackend
        let effort = settings.reasoningEffort
        engine.aiHandler = { role, prompt in
            let messages: [[String: Any]] = [
                ["role": "system", "content": "你是 Super-agent 架构中的 \(role)。请简洁专业地完成任务。"],
                ["role": "user", "content": prompt]
            ]
            let obj = await APIService.once(baseURL: base, apiKey: key, model: model,
                                            messages: messages, tools: nil,
                                            localBackend: local, reasoningEffort: effort)
            if let o = obj, let choices = o["choices"] as? [[String: Any]],
               let first = choices.first, let msg = first["message"] as? [String: Any],
               let content = msg["content"] as? String, !content.isEmpty {
                return content
            }
            return "（AI 未返回内容，请检查 API 配置）"
        }
    }
}
