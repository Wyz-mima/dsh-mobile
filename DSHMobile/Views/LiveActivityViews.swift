//
//  LiveActivityViews.swift
//  DSHMobile — 苹果生态深度功能（第二轮）：实时活动 / 动态岛 本地模拟预览与配置 UI
//
//  说明：
//  - 所有"动态岛 / 锁屏卡片"均为 SwiftUI 本地绘制的示意视图，不调用 ActivityKit、
//    不启动真实 Live Activity，不会与系统 UI 混淆，也没有 App Extension / 权限成本。
//  - 视图刻意拆小，避免 SwiftUI 类型检查超时；只用系统框架 SwiftUI + UIKit。
//  - 等宽字体统一走 UIFont.monospacedSystemFont(ofSize:weight:)，符合工程编译约束。
//

import SwiftUI
import UIKit

// MARK: - 字体工具

private enum DSHAFonts {
    /// 工程约束：UIFont 等宽必须使用 monospacedSystemFont(ofSize:weight:)。
    static func mono(_ size: CGFloat, weight: UIFont.Weight = .regular) -> Font {
        Font(UIFont.monospacedSystemFont(ofSize: size, weight: weight))
    }
}

// MARK: - 一、状态徽章

struct DSHActivityPhaseBadge: View {
    let phase: DSHAActivityPhase

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(phase.isLive ? Color.green : Color.secondary)
                .frame(width: 6, height: 6)
            Text(phase.label)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

// MARK: - 二、动态岛·紧凑预览

struct DSHIslandCompactPreview: View {
    let snapshot: DSHActivitySnapshot
    let prefs: DSHActivityPreferences

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                icon
                textStack
                Spacer(minLength: 2)
                Text(DSHActivityText.trailing(snapshot, prefs: prefs))
                    .font(DSHAFonts.mono(12, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(height: 62)

            if prefs.showProgress && snapshot.phase.showsProgress {
                ProgressView(value: snapshot.progress)
                    .tint(.blue)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            }
        }
        .frame(maxWidth: 360)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
        .foregroundStyle(.white)
        .overlay {
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 12, y: 6)
        .accessibilityLabel(DSHActivityText.accessibility(snapshot, prefs: prefs))
    }

    private var icon: some View {
        ZStack {
            Circle()
                .fill(Color.blue.opacity(0.28))
                .frame(width: 34, height: 34)
            Image(systemName: snapshot.phase.symbol)
                .font(.system(size: 15, weight: .semibold))
        }
    }

    @ViewBuilder
    private var textStack: some View {
        switch prefs.compactStyle {
        case .standard:
            VStack(alignment: .leading, spacing: 2) {
                Text(DSHActivityText.title(snapshot, prefs: prefs))
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(DSHActivityText.detail(snapshot, prefs: prefs))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }
        case .minimal:
            Text(DSHActivityText.title(snapshot, prefs: prefs))
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
        case .detailed:
            VStack(alignment: .leading, spacing: 2) {
                Text(DSHActivityText.title(snapshot, prefs: prefs))
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(DSHActivityText.modelLine(snapshot, prefs: prefs))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
                Text(snapshot.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - 三、动态岛·展开预览

struct DSHIslandExpandedPreview: View {
    let snapshot: DSHActivitySnapshot
    let prefs: DSHActivityPreferences

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Text(DSHActivityText.detail(snapshot, prefs: prefs))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(2)
            if prefs.showProgress {
                ProgressView(value: snapshot.progress)
                    .tint(.blue)
            }
            stats
            if snapshot.phase == .awaitingApproval {
                approvalHint
            }
        }
        .padding(16)
        .frame(maxWidth: 360, alignment: .leading)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .foregroundStyle(.white)
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 12, y: 6)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: snapshot.phase.symbol)
                .font(.title3)
            Text(DSHActivityText.title(snapshot, prefs: prefs))
                .font(.headline)
            Spacer()
            DSHActivityPhaseBadge(phase: snapshot.phase)
        }
    }

    private var stats: some View {
        HStack(spacing: 14) {
            stat("模型", snapshot.model)
            if prefs.showTokenCount {
                stat("Tokens", "\(snapshot.tokenCount)")
            }
            stat("阶段", snapshot.phase.label)
        }
    }

    private func stat(_ key: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(key).font(.caption2).foregroundStyle(.white.opacity(0.5))
            Text(value).font(DSHAFonts.mono(12, weight: .semibold)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var approvalHint: some View {
        HStack(spacing: 6) {
            Image(systemName: "hand.raised.fingers.spread")
            Text("工具 \(snapshot.toolName) 等待确认（点按深链可授权）")
                .font(.caption2)
                .lineLimit(2)
        }
        .padding(10)
        .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - 四、锁屏 / 通知中心卡片预览

struct DSHLockScreenPreview: View {
    let snapshot: DSHActivitySnapshot
    let prefs: DSHActivityPreferences

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("DSH Mobile", systemImage: "sparkles")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(snapshot.phase.label)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.8))
            }
            Text(DSHActivityText.title(snapshot, prefs: prefs))
                .font(.title3.weight(.semibold))
                .lineLimit(1)
            Text(DSHActivityText.detail(snapshot, prefs: prefs))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(2)
            if prefs.showProgress && snapshot.phase.showsProgress {
                ProgressView(value: snapshot.progress).tint(.white)
            }
            HStack(spacing: 12) {
                Text(DSHActivityText.modelLine(snapshot, prefs: prefs))
                Spacer()
                Text(String(format: "%.0f%%", snapshot.progress * 100))
                    .font(DSHAFonts.mono(12, weight: .semibold))
            }
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.8))
        }
        .padding(16)
        .frame(maxWidth: 360, alignment: .leading)
        .background(
            LinearGradient(colors: [.blue.opacity(0.85), .purple.opacity(0.85)],
                           startPoint: .topLeading,
                           endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.2), radius: 10, y: 5)
    }
}

// MARK: - 五、状态时间轴

struct DSHActivityStateTimeline: View {
    let events: [DSHAActivityEvent]
    let cursor: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(0..<events.count, id: \.self) { index in
                HStack(spacing: 8) {
                    Image(systemName: marker(index))
                        .font(.caption)
                        .foregroundStyle(index <= cursor ? Color.blue : Color.secondary)
                    Text(events[index].label)
                        .font(.caption)
                        .foregroundStyle(index <= cursor ? Color.primary : Color.secondary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
        }
    }

    private func marker(_ index: Int) -> String {
        if index < cursor { return "checkmark.circle.fill" }
        if index == cursor { return "circle.fill" }
        return "circle"
    }
}

// MARK: - 六、配置表单

struct DSHActivityPreferencesView: View {
    @Binding var prefs: DSHActivityPreferences

    var body: some View {
        Form {
            Section("开关") {
                Toggle("启用实时活动", isOn: $prefs.enabled)
                Toggle("完成后保留卡片", isOn: $prefs.keepAfterFinish)
            }
            Section("显示内容") {
                Toggle("显示 Token 数", isOn: $prefs.showTokenCount)
                Toggle("显示工具名", isOn: $prefs.showToolName)
                Toggle("显示进度条", isOn: $prefs.showProgress)
                Picker("紧凑样式", selection: $prefs.compactStyle) {
                    ForEach(DSHActivityPreferences.CompactStyle.allCases, id: \.self) { style in
                        Text(styleName(style)).tag(style)
                    }
                }
            }
            Section("隐私与刷新") {
                Toggle("隐藏提问正文", isOn: $prefs.hidePromptText)
                Text("打开后锁屏卡片只展示状态，不落地提问原文。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Picker("模拟刷新间隔", selection: $prefs.refreshInterval) {
                    Text("0.5 秒").tag(0.5)
                    Text("1 秒").tag(1.0)
                    Text("2 秒").tag(2.0)
                }
            }
        }
        .navigationTitle("实时活动设置")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func styleName(_ style: DSHActivityPreferences.CompactStyle) -> String {
        switch style {
        case .standard: return "标准"
        case .minimal: return "极简"
        case .detailed: return "详细"
        }
    }
}

// MARK: - 七、接入说明（页内展示）

struct DSHActivityIntegrationNotes: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("真实启用所需步骤").font(.headline)
            note("1", "主 App target 增加 ActivityKit 代码，定义 ActivityAttributes + ContentState；字段与本模块快照一致。")
            note("2", "Info.plist 添加 NSSupportsLiveActivities = YES（布尔）。")
            note("3", "锁屏 / 动态岛视图使用 ActivityView / DynamicIsland，不复用本模块的模拟视图。")
            note("4", "需要远程推送更新时再申请对应能力；纯本地开始/结束无需推送。")
            note("5", "本模块未使用任何 iOS 26 API；追加时须 #if compiler(>=6.2) + if #available(iOS 26, *) 双保护。")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ index: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(index)
                .font(DSHAFonts.mono(11, weight: .bold))
                .foregroundStyle(.blue)
            Text(text).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 八、聚合入口

/// 可直接放进 FeaturesHubView 的 .sheet。不依赖 ChatViewModel，零耦合。
struct DSHActivityHubView: View {
    var currentSessionTitle: String = "DeepSeek 对话"

    @State private var prefs = DSHActivityPreferences()
    @State private var snapshot = DSHActivitySnapshot()
    @State private var cursor = 0
    @State private var autoPlay = false
    @State private var presentation: DSHAPresentation = .islandCompact
    @State private var showPayload = false

    private var script: [DSHAActivityEvent] {
        [
            .start(title: currentSessionTitle, model: "deepseek-chat"),
            .queued(position: 2),
            .connected,
            .progress(value: 0.15, token: 24),
            .progress(value: 0.52, token: 136),
            .toolApproval(name: "read_file"),
            .approvalGranted,
            .progress(value: 0.86, token: 402),
            .finish(token: 512, elapsed: 18.4)
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statusHeader
                    presentationPicker
                    previewStage
                    simulatorPanel
                    timelineCard
                    NavigationLink {
                        DSHActivityPreferencesView(prefs: $prefs)
                    } label: {
                        Label("配置实时活动", systemImage: "gearshape")
                    }
                    payloadCard
                    DSHActivityIntegrationNotes()
                }
                .padding()
            }
            .navigationTitle("实时活动")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { prefs = DSHActivityPreferencesStore.shared.value }
            .onChange(of: prefs) { _, newValue in
                DSHActivityPreferencesStore.shared.value = newValue
            }
            .task(id: "\(autoPlay)-\(prefs.refreshInterval)") {
                guard autoPlay else { return }
                let nanos = UInt64(max(0.2, prefs.refreshInterval) * 1_000_000_000)
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: nanos)
                    if Task.isCancelled { break }
                    await MainActor.run { advance() }
                }
            }
        }
    }

    // MARK: 子视图

    private var statusHeader: some View {
        HStack {
            DSHActivityPhaseBadge(phase: snapshot.phase)
            Spacer()
            Text(snapshot.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var presentationPicker: some View {
        Picker("预览位置", selection: $presentation) {
            ForEach(DSHAPresentation.allCases) { item in
                Text(item.rawValue).tag(item)
            }
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private var previewStage: some View {
        VStack(spacing: 8) {
            switch presentation {
            case .islandCompact:
                DSHIslandCompactPreview(snapshot: snapshot, prefs: prefs)
            case .islandExpanded:
                DSHIslandExpandedPreview(snapshot: snapshot, prefs: prefs)
            case .lockScreen:
                DSHLockScreenPreview(snapshot: snapshot, prefs: prefs)
            }
            Text("本地模拟视图，不代表真实系统渲染")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    @MainActor
    private var simulatorPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("状态模拟").font(.headline)
            HStack(spacing: 10) {
                Button { advance() } label: {
                    Label("单步", systemImage: "forward.frame")
                }
                Button { autoPlay.toggle() } label: {
                    Label(autoPlay ? "暂停" : "播放",
                          systemImage: autoPlay ? "pause.fill" : "play.fill")
                }
                Button(role: .destructive) { fail() } label: {
                    Label("失败", systemImage: "exclamationmark.triangle")
                }
            }
            .buttonStyle(.bordered)
            Button { reset() } label: {
                Label("用当前会话标题重播", systemImage: "arrow.counterclockwise")
            }
            .font(.caption)
        }
    }

    private var timelineCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("事件回放").font(.headline)
            DSHActivityStateTimeline(events: script, cursor: cursor)
        }
        .padding(12)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 12))
    }

    private var payloadCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            DisclosureGroup("导出 ContentState（供快捷指令 / 推送参考）", isExpanded: $showPayload) {
                Text(DSHActivityPayload.contentStateJSON(snapshot, prefs: prefs))
                    .font(DSHAFonts.mono(10))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption)
        }
    }

    // MARK: 动作

    @MainActor
    private func advance() {
        let events = script
        if cursor >= events.count {
            reset()
            return
        }
        let event = events[cursor]
        cursor += 1
        withAnimation(.easeInOut(duration: 0.25)) {
            snapshot = DSHActivitySnapshot.reduce(snapshot, event: event)
        }
    }

    @MainActor
    private func fail() {
        withAnimation {
            snapshot = DSHActivitySnapshot.reduce(snapshot, event: .fail(message: "网络中断"))
        }
    }

    @MainActor
    private func reset() {
        cursor = 0
        withAnimation {
            snapshot = DSHActivitySnapshot.reduce(
                snapshot,
                event: .start(title: currentSessionTitle, model: "deepseek-chat")
            )
        }
        cursor = 1
    }
}
