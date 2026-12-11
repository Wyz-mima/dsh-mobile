import Foundation
import SwiftUI

// MARK: - 主视图

struct StreamRenderLabView: View {
    @StateObject private var core = StreamRenderLabCore()
    @State private var promptDraft = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) { statusBanner; controlsCard; monitorCard; outputCard; historyCard }
                    .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("流式渲染实验室")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { promptDraft = core.config.userPrompt }
        }
    }

    private var statusBanner: some View {
        HStack(spacing: 10) {
            Circle().fill(phaseTint(core.phase)).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(core.phase.label).font(.headline).foregroundStyle(phaseTint(core.phase))
                Text(core.notice).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("渲染参数").font(.headline)
            Picker("分词模式", selection: Binding(get: { core.config.mode }, set: { core.config.mode = $0 })) {
                ForEach(StreamRenderLabMode.allCases) { Text($0.name).tag($0) }
            }.pickerStyle(.segmented)
            sliderRow("token 速率", Binding(get: { core.config.tokensPerSecond }, set: { core.config.tokensPerSecond = $0 }), 2...80, 1, "\(Int(core.config.tokensPerSecond)) tok/s")
            if core.config.mode == .batch {
                Stepper("批量大小：\(core.config.batchSize) 字符", value: Binding(get: { core.config.batchSize }, set: { core.config.batchSize = $0 }), in: 2...40).font(.subheadline)
            }
            sliderRow("首字延迟模拟", Binding(get: { Double(core.config.firstTokenDelayMs) }, set: { core.config.firstTokenDelayMs = Int($0) }), 0...1500, 50, "\(core.config.firstTokenDelayMs) ms")
            Toggle("显示思考过程分段", isOn: Binding(get: { core.config.showThinking }, set: { core.config.showThinking = $0 })).font(.subheadline)
            if core.config.showThinking {
                sliderRow("思考段倍速", Binding(get: { core.config.thinkingSpeedMultiplier }, set: { core.config.thinkingSpeedMultiplier = $0 }), 1...6, 0.2, String(format: "%.1fx", core.config.thinkingSpeedMultiplier))
            }
            Toggle("接入匿名 API 真实流（失败自动降级）", isOn: Binding(get: { core.config.useLiveAPI }, set: { core.config.useLiveAPI = $0 })).font(.subheadline)
            TextField("提示词", text: $promptDraft, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(2...4).font(.footnote)
            Button("应用提示词并保存配置") { core.config.userPrompt = promptDraft; core.saveConfig() }.font(.caption)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                Button { core.start() } label: { Label("开始", systemImage: "play.fill") }
                Button { core.pauseResume() } label: { Label(core.phase == .paused ? "继续" : "暂停", systemImage: core.phase == .paused ? "play" : "pause") }
                    .disabled(!(core.phase == .streaming || core.phase == .thinking || core.phase == .paused))
                Button { core.interrupt() } label: { Label("打断", systemImage: "stop.fill") }
                    .disabled(!(core.phase == .streaming || core.phase == .thinking || core.phase == .paused))
                Button { core.replay() } label: { Label("重放", systemImage: "arrow.triangle.2.circlepath") }
                Button { core.reset() } label: { Label("重置", systemImage: "arrow.counterclockwise") }
                Button { core.saveConfig() } label: { Label("保存配置", systemImage: "square.and.arrow.down") }
            }.buttonStyle(.bordered).font(.caption)
        }.streamRenderLabCard()
    }

    private func sliderRow(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double, _ display: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(display).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
        }
    }

    private var monitorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("实时指标").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                StreamRenderLabMetricTile(title: "首字延迟", value: "\(core.stats.firstTokenLatencyMs)ms", tint: .blue)
                StreamRenderLabMetricTile(title: "吞吐", value: String(format: "%.1f", core.stats.throughput) + " tok/s", tint: .green)
                StreamRenderLabMetricTile(title: "已输出", value: "\(core.stats.emittedTokens) tok", tint: .purple)
                StreamRenderLabMetricTile(title: "最大间隔", value: "\(core.stats.maxGapMs)ms", tint: .orange)
                StreamRenderLabMetricTile(title: "总耗时", value: "\(core.stats.elapsedMs)ms", tint: .teal)
                StreamRenderLabMetricTile(title: "阶段", value: core.phase.label, tint: phaseTint(core.phase))
            }
            Text("Token 间隔时间线（柱越高越慢）").font(.caption).foregroundStyle(.secondary)
            StreamRenderLabTimelineBars(events: core.tokenTimeline)
            if core.tokenTimeline.isEmpty {
                Text("运行后显示 token 间隔采样").font(.caption2).foregroundStyle(.tertiary)
            }
        }.streamRenderLabCard()
    }

    private var outputCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("渲染输出").font(.headline)
                Spacer()
                Text(core.renderedText.isEmpty ? "—" : "\(core.renderedText.count) 字符").font(.caption).foregroundStyle(.secondary)
            }
            if core.config.showThinking && !core.thinkingText.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Label("思考过程", systemImage: "lightbulb").font(.caption).foregroundStyle(.purple)
                    Text(core.thinkingText).font(.footnote).foregroundStyle(.secondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.purple.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
            if core.renderedText.isEmpty {
                Text("点击「开始」后，内容会按所选模式增量出现。")
                    .font(.footnote).foregroundStyle(.tertiary).frame(minHeight: 80, alignment: .topLeading)
            } else {
                StreamRenderLabMarkdownView(text: core.renderedText).frame(minHeight: 80, alignment: .topLeading)
            }
        }.streamRenderLabCard()
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("运行历史").font(.headline)
                Spacer()
                Button("清空") { core.clearHistory() }.font(.caption)
            }
            if core.runHistory.isEmpty {
                Text("暂无记录，运行后自动保存到本机").font(.caption).foregroundStyle(.tertiary)
            } else {
                ForEach(core.runHistory) { record in
                    HStack(spacing: 8) {
                        Image(systemName: record.completed ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(record.completed ? Color.green : Color.orange)
                        Text(record.mode.name + " · \(Int(record.tokensPerSecond)) tok/s").font(.caption)
                        Spacer()
                        Text("\(record.tokens) tok · TTFT \(record.ttftMs)ms").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }.streamRenderLabCard()
    }

    private func phaseTint(_ phase: StreamRenderLabPhase) -> Color {
        Self.tints[phase] ?? .gray
    }
    private static let tints: [StreamRenderLabPhase: Color] = [
        .idle: .gray, .thinking: .purple, .streaming: .blue, .paused: .orange,
        .interrupted: .red, .degraded: .yellow, .completed: .green
    ]
}

// MARK: - 通用卡片样式

private struct StreamRenderLabCardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
private extension View {
    func streamRenderLabCard() -> some View { modifier(StreamRenderLabCardStyle()) }
}

// MARK: - 指标卡片

struct StreamRenderLabMetricTile: View {
    let title: String
    let value: String
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Token 间隔时间线（纯 SwiftUI 矩形，不在 Canvas 中绘制文字）

struct StreamRenderLabTimelineBars: View {
    let events: [StreamRenderLabTokenEvent]
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(events) { event in
                let height = CGFloat(min(44, max(5, event.gapMs / 6)))
                RoundedRectangle(cornerRadius: 2)
                    .fill(event.gapMs > 120 ? Color.orange : Color.blue)
                    .frame(width: 5, height: height)
            }
        }.frame(height: 48, alignment: .bottom)
    }
}

// MARK: - 增量 Markdown 渲染（未闭合语法容错，流式半截内容稳定显示）

struct StreamRenderLabMarkdownView: View {
    let text: String
    private var lines: [String] { text.components(separatedBy: "\n") }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, raw in lineView(raw) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder
    private func lineView(_ raw: String) -> some View {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty {
            Spacer().frame(height: 4)
        } else if line.hasPrefix("### ") {
            Text(styledInline(String(line.dropFirst(4)))).font(.headline)
        } else if line.hasPrefix("## ") {
            Text(styledInline(String(line.dropFirst(3)))).font(.title3.weight(.bold))
        } else if line.hasPrefix("# ") {
            Text(styledInline(String(line.dropFirst(2)))).font(.title2.weight(.bold))
        } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•").foregroundStyle(.blue)
                Text(styledInline(String(line.dropFirst(2)))).font(.body)
            }
        } else if line.hasPrefix("> ") {
            Text(styledInline(String(line.dropFirst(2)))).font(.body).italic().foregroundStyle(.secondary)
        } else if line.hasPrefix("```") {
            Text(line).font(.system(.footnote, design: .monospaced)).foregroundStyle(.secondary)
        } else {
            Text(styledInline(line)).font(.body)
        }
    }
    /// 解析行内 **粗体** 与 `代码`；未闭合标记按普通文本渲染
    private func styledInline(_ raw: String) -> AttributedString {
        var output = AttributedString()
        var buffer = ""
        var index = raw.startIndex
        func flush() {
            if !buffer.isEmpty { output.append(AttributedString(buffer)); buffer = "" }
        }
        while index < raw.endIndex {
            let tail = raw[index...]
            if tail.hasPrefix("**") {
                let bodyStart = raw.index(index, offsetBy: 2)
                if let close = raw.range(of: "**", range: bodyStart..<raw.endIndex) {
                    flush()
                    var piece = AttributedString(String(raw[bodyStart..<close.lowerBound]))
                    piece.font = Font.system(.body, design: .default).bold()
                    output.append(piece); index = close.upperBound; continue
                }
            }
            if tail.hasPrefix("`") {
                let bodyStart = raw.index(after: index)
                if let close = raw.range(of: "`", range: bodyStart..<raw.endIndex) {
                    flush()
                    var piece = AttributedString(String(raw[bodyStart..<close.lowerBound]))
                    piece.font = Font.system(.footnote, design: .monospaced)
                    piece.backgroundColor = Color.gray.opacity(0.18)
                    output.append(piece); index = close.upperBound; continue
                }
            }
            buffer.append(raw[index]); index = raw.index(after: index)
        }
        flush()
        return output
    }
}
