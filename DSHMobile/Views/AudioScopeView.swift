//  AudioScopeView.swift
//  DSHMobile · 多模态方向：实时音频示波器 / 频谱可视化（SwiftUI Canvas 自绘）
//
//  配套 AudioScopeFeature.swift。视图 body 拆成小的 @ViewBuilder 属性与独立子视图，
//  避免大型 body 触发 SwiftUI 类型检查超时；详情用 .sheet(item:) + Identifiable 快照，
//  不使用 fullScreenCover 绑定裸 UUID。

import SwiftUI
import UIKit

// MARK: - 时间字体（UIFont 等宽统一走 monospacedSystemFont）

private enum AudioScopeStyle {
    static var monoFont: Font {
        Font(UIFont.monospacedSystemFont(ofSize: 11, weight: .medium))
    }
}

// MARK: - 频谱 Canvas

struct AudioSpectrumCanvas: View {
    let frame: AudioScopeFrame

    var body: some View {
        Canvas { context, size in
            drawBars(context: &context, size: size)
            drawBaseline(context: &context, size: size)
            drawScaleLabels(context: &context, size: size)
        }
    }

    private func drawBars(context: inout GraphicsContext, size: CGSize) {
        let count = max(1, frame.bands.count)
        let gap: CGFloat = 2
        let width = max(1, (size.width - gap * CGFloat(count - 1)) / CGFloat(count))
        let baseline = size.height - 16
        let gradient = Gradient(colors: [Color.teal.opacity(0.45), Color.cyan, Color.blue])
        for (i, value) in frame.bands.enumerated() {
            let height = max(1.5, CGFloat(value) * (size.height - 22))
            let rect = CGRect(x: CGFloat(i) * (width + gap),
                              y: baseline - height,
                              width: width,
                              height: height)
            context.fill(Path(rect), with: .linearGradient(
                gradient,
                startPoint: CGPoint(x: 0, y: rect.minY),
                endPoint: CGPoint(x: 0, y: rect.maxY)
            ))
        }
    }

    private func drawBaseline(context: inout GraphicsContext, size: CGSize) {
        var line = Path()
        let y = size.height - 16
        line.move(to: CGPoint(x: 0, y: y))
        line.addLine(to: CGPoint(x: size.width, y: y))
        context.stroke(line, with: .color(Color.white.opacity(0.18)), lineWidth: 1)
    }

    private func drawScaleLabels(context: inout GraphicsContext, size: CGSize) {
        guard size.width > 200 else { return }   // 缩略图不画刻度，避免拥挤
        let labels: [(Int, String)] = [(0, "60"), (7, "250"), (14, "1k"), (21, "4k")]
        for (band, text) in labels {
            guard band < frame.bands.count else { continue }
            let x = size.width * CGFloat(band) / CGFloat(frame.bands.count)
            let label = Text(text)
                .font(.system(size: 9, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.45))
            context.draw(label, in: CGRect(x: x, y: size.height - 14, width: 34, height: 13))
        }
    }
}

// MARK: - 波形 Canvas

struct AudioWaveformCanvas: View {
    let frame: AudioScopeFrame

    var body: some View {
        Canvas { context, size in
            let mid = size.height / 2
            drawCenter(context: &context, size: size, mid: mid)
            drawSamples(context: &context, size: size, mid: mid)
        }
    }

    private func drawCenter(context: inout GraphicsContext, size: CGSize, mid: CGFloat) {
        var line = Path()
        line.move(to: CGPoint(x: 0, y: mid))
        line.addLine(to: CGPoint(x: size.width, y: mid))
        context.stroke(line, with: .color(Color.white.opacity(0.16)), lineWidth: 1)
    }

    private func drawSamples(context: inout GraphicsContext, size: CGSize, mid: CGFloat) {
        let values = frame.waveform
        guard !values.isEmpty else { return }
        let step = size.width / CGFloat(values.count)
        let color = Color.cyan.opacity(0.85)
        for (i, sample) in values.enumerated() {
            let height = max(1, CGFloat(sample) * mid * 0.9)
            let rect = CGRect(x: CGFloat(i) * step,
                              y: mid - height,
                              width: max(1, step - 1),
                              height: height * 2)
            context.fill(Path(rect), with: .color(color))
        }
    }
}

// MARK: - RMS 历史走势 Canvas

struct AudioLevelHistoryCanvas: View {
    let values: [Float]

    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            var path = Path()
            for (i, value) in values.enumerated() {
                let x = size.width * CGFloat(i) / CGFloat(values.count - 1)
                let y = size.height - CGFloat(min(1, max(0, value))) * size.height
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(Color.mint.opacity(0.9)), lineWidth: 1.5)
        }
    }
}

// MARK: - 电平表

struct AudioLevelMeter: View {
    let rms: Float
    let peakHold: Float
    let clipping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(LinearGradient(colors: [.green, .yellow, .orange],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: geo.size.width * CGFloat(min(1, rms)))
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2)
                        .offset(x: geo.size.width * CGFloat(min(1, peakHold)))
                }
            }
            .frame(height: 10)
        }
    }

    private var header: some View {
        HStack {
            Text("输入电平").font(.caption).foregroundStyle(.secondary)
            Spacer()
            if clipping {
                Label("削波", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2).foregroundStyle(.orange)
            }
            Text(String(format: "%+.1f dB", 20 * log10(max(rms, 0.000001))))
                .font(AudioScopeStyle.monoFont)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - 冻结帧缩略条

struct AudioSnapshotStrip: View {
    let snapshots: [SpectrumSnapshot]
    let onSelect: (SpectrumSnapshot) -> Void

    var body: some View {
        if snapshots.isEmpty {
            Text("采集时点「冻结此帧」可保存当前频谱，之后可与新波形并排对比。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(snapshots) { snapshot in
                        Button { onSelect(snapshot) } label: { thumbnail(snapshot) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func thumbnail(_ snapshot: SpectrumSnapshot) -> some View {
        VStack(spacing: 4) {
            AudioSpectrumCanvas(frame: snapshot.frame)
                .frame(height: 52)
                .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
            Text(snapshot.label)
                .font(.caption2)
                .lineLimit(1)
        }
        .frame(width: 116)
        .padding(6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - 主视图

struct AudioScopeView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var engine = AudioScopeEngine()
    @State private var selectedSnapshot: SpectrumSnapshot?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    statusCard
                    visualCard
                    meterCard
                    controlCard
                    snapshotSection
                    tipText
                }
                .padding()
            }
            .navigationTitle("音频示波器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .sheet(item: $selectedSnapshot) { snapshot in
            AudioScopeSnapshotDetailView(snapshot: snapshot) { deleted in
                engine.removeSnapshot(deleted)
                selectedSnapshot = nil
            }
        }
        .onAppear { engine.checkPermission() }
        .onDisappear { engine.stop() }
    }

    // MARK: 区块

    @ViewBuilder
    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(engine.isRunning ? "正在采集" : "待机",
                      systemImage: engine.isRunning ? "waveform" : "waveform.slash")
                    .foregroundStyle(engine.isRunning ? .green : .secondary)
                Spacer()
                Text(AudioScopeTime.text(engine.elapsed))
                    .font(AudioScopeStyle.monoFont)
                    .foregroundStyle(.secondary)
            }
            if let granted = engine.permissionGranted, !granted {
                Text("麦克风未授权：请到「设置 > 隐私与安全性 > 麦克风」中允许。")
                    .font(.caption2).foregroundStyle(.orange)
            }
            if !engine.errorMessage.isEmpty {
                Text(engine.errorMessage).font(.caption2).foregroundStyle(.red)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var visualCard: some View {
        VStack(spacing: 10) {
            Picker("显示模式", selection: $engine.mode) {
                Text("频谱").tag(0)
                Text("波形").tag(1)
            }
            .pickerStyle(.segmented)
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.55))
                if engine.mode == 0 {
                    AudioSpectrumCanvas(frame: engine.frame).padding(12)
                } else {
                    AudioWaveformCanvas(frame: engine.frame).padding(12)
                }
            }
            .frame(height: 190)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private var meterCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            AudioLevelMeter(rms: engine.frame.rms,
                            peakHold: engine.peakHold,
                            clipping: engine.frame.clipping)
            AudioLevelHistoryCanvas(values: engine.rmsHistory)
                .frame(height: 56)
                .padding(8)
                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var controlCard: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    if engine.isRunning { engine.stop() } else { engine.start() }
                } label: {
                    Label(engine.isRunning ? "停止采集" : "开始采集",
                          systemImage: engine.isRunning ? "stop.circle.fill" : "mic.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button { engine.freezeSnapshot() } label: {
                    Label("冻结此帧", systemImage: "snowflake")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!engine.isRunning)
            }
            HStack {
                Text("灵敏度").font(.caption)
                Slider(value: $engine.sensitivity, in: 0.5...2.5, step: 0.1)
                Text(String(format: "%.1f×", engine.sensitivity))
                    .font(AudioScopeStyle.monoFont)
                    .frame(width: 46)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private var snapshotSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("冻结帧（\(engine.snapshots.count)）").font(.headline)
                Spacer()
                if !engine.snapshots.isEmpty {
                    Button("清空") { engine.clearSnapshots() }.font(.caption)
                }
            }
            AudioSnapshotStrip(snapshots: engine.snapshots) { snapshot in
                selectedSnapshot = snapshot
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var tipText: some View {
        Text("全部分析在本机完成：麦克风 PCM 经 AVAudioEngine 取样，24 段 Goertzel 频谱与波形由 Canvas 自绘，不上传音频。")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }
}

// MARK: - 冻结帧详情（Identifiable item sheet）

struct AudioScopeSnapshotDetailView: View {
    let snapshot: SpectrumSnapshot
    let onDelete: (SpectrumSnapshot) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    AudioSpectrumCanvas(frame: snapshot.frame)
                        .frame(height: 240)
                        .padding(12)
                        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
                    infoCard
                    Button(role: .destructive) {
                        onDelete(snapshot)
                        dismiss()
                    } label: {
                        Label("删除此帧", systemImage: "trash").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
            }
            .navigationTitle(snapshot.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            infoRow("保存时间", DateFormatter.localizedString(from: snapshot.createdAt,
                                                              dateStyle: .none,
                                                              timeStyle: .medium))
            infoRow("RMS 电平", String(format: "%.3f", snapshot.frame.rms))
            infoRow("峰值", String(format: "%.3f", snapshot.frame.peak))
            infoRow("削波", snapshot.frame.clipping ? "是" : "否")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(AudioScopeStyle.monoFont)
        }
    }
}
