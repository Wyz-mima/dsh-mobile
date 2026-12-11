import SwiftUI
import UIKit

// MARK: - 节拍器主视图
struct MetronomeView: View {
    @StateObject private var engine = MetronomeEngine()
    @State private var newPresetName = ""
    private let maxLean: Double = 26

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    bpmHeader
                    bpmSliderSection
                    tapTempoSection
                    timeSignatureSection
                    subdivisionSection
                    visualBeatSection
                    transportSection
                    accelerandoSection
                    presetsSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("节拍器")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: BPM 大数字 + 步进
    private var bpmHeader: some View {
        VStack(spacing: 8) {
            Text("当前速度").font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(engine.bpm)")
                    .font(.system(size: 66, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("BPM").font(.title3).foregroundStyle(.secondary)
            }
            if let tap = engine.tapTempoBPM {
                Text("测速结果 \(tap) BPM · 采样 \(engine.tapCount) 次")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                    .transition(.opacity)
            }
            HStack(spacing: 40) {
                Button { engine.stepBPM(-1) } label: {
                    Image(systemName: "minus.circle.fill").font(.system(size: 34))
                }
                Button { engine.stepBPM(1) } label: {
                    Image(systemName: "plus.circle.fill").font(.system(size: 34))
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: BPM 滑块
    private var bpmSliderSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("速度范围").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text("30 – 240").font(.caption).foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { Double(engine.bpm) },
                set: { engine.setBPM(Int($0.rounded())) }
            ), in: 30...240, step: 1).tint(Color.accentColor)
            HStack {
                ForEach([40, 60, 90, 120, 160, 200], id: \.self) { mark in
                    Text("\(mark)").font(.caption2).foregroundStyle(.tertiary)
                    if mark != 200 { Spacer(minLength: 2) }
                }
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: 点击测速
    private var tapTempoSection: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.easeOut(duration: 0.12)) { engine.registerTap() }
            } label: {
                HStack {
                    Image(systemName: "hand.tap.fill")
                    Text("轻点测速").fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            Button {
                engine.resetTapTempo()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .padding(12)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: 拍号选择
    private var timeSignatureSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("拍号").font(.subheadline).foregroundStyle(.secondary)
            Picker("拍号", selection: Binding(
                get: { engine.timeSignature },
                set: { engine.selectTimeSignature($0) }
            )) {
                ForEach(MetronomeTimeSignature.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .pickerStyle(.segmented)
            Text(accentHint).font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var accentHint: String {
        if engine.timeSignature == .sixEight {
            return "每小节 6 拍 · 复拍子重音落在第 1、4 拍"
        }
        return "每小节 \(engine.timeSignature.beatsPerBar) 拍 · 重音落在第 1 拍"
    }

    // MARK: 细分选择
    private var subdivisionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("每拍细分").font(.subheadline).foregroundStyle(.secondary)
            Picker("细分", selection: Binding(
                get: { engine.subdivision },
                set: { engine.selectSubdivision($0) }
            )) {
                ForEach(MetronomeSubdivision.allCases) { value in
                    Text(value.label).tag(value)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: 摆锤动画 + 拍点高亮
    private var visualBeatSection: some View {
        VStack(spacing: 16) {
            MetronomePendulumView(angle: pendulumAngle)
            beatDotsRow
            subdivisionDotsRow
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var pendulumAngle: Double {
        guard engine.isPlaying else { return 0 }
        return engine.beatCounter % 2 == 0 ? -maxLean : maxLean
    }

    private var beatDotsRow: some View {
        HStack(spacing: 14) {
            ForEach(0..<engine.timeSignature.beatsPerBar, id: \.self) { index in
                let active = index == engine.currentBeat
                Circle()
                    .fill(active ? Color.accentColor : Color.secondary.opacity(0.22))
                    .frame(width: active ? 24 : 17, height: active ? 24 : 17)
                    .overlay(Circle()
                        .stroke(engine.timeSignature.accentBeats.contains(index) ? Color.orange : Color.clear,
                                lineWidth: 2))
                    .animation(.easeOut(duration: 0.08), value: engine.currentBeat)
            }
        }
    }

    private var subdivisionDotsRow: some View {
        HStack(spacing: 7) {
            ForEach(0..<engine.subdivision.rawValue, id: \.self) { index in
                Circle()
                    .fill(index == engine.currentSubTick ? Color.orange : Color.secondary.opacity(0.22))
                    .frame(width: 8, height: 8)
                    .animation(.easeOut(duration: 0.05), value: engine.currentSubTick)
            }
        }
        .frame(height: 8)
    }

    // MARK: 播放 / 停止
    private var transportSection: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { engine.togglePlay() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: engine.isPlaying ? "stop.fill" : "play.fill")
                Text(engine.isPlaying ? "停止" : "开始演奏").fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(engine.isPlaying ? Color.red : Color.accentColor,
                        in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    // MARK: 渐快练习
    private var accelerandoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("渐快练习（自动爬升）", isOn: Binding(
                get: { engine.accelerando.isEnabled },
                set: { enabled in
                    var config = engine.accelerando
                    config.isEnabled = enabled
                    engine.updateAccelerando(config)
                }
            ))
            if engine.accelerando.isEnabled {
                Divider()
                intStepper(title: "起始 BPM", value: Binding(
                    get: { engine.accelerando.startBPM },
                    set: { v in var c = engine.accelerando; c.startBPM = v; engine.updateAccelerando(c) }
                ), range: 30...200)
                intStepper(title: "目标 BPM", value: Binding(
                    get: { engine.accelerando.targetBPM },
                    set: { v in var c = engine.accelerando; c.targetBPM = v; engine.updateAccelerando(c) }
                ), range: 40...240)
                intStepper(title: "每次加速", value: Binding(
                    get: { engine.accelerando.stepBPM },
                    set: { v in var c = engine.accelerando; c.stepBPM = v; engine.updateAccelerando(c) }
                ), range: 1...20)
                intStepper(title: "每 N 小节", value: Binding(
                    get: { engine.accelerando.barsPerStep },
                    set: { v in var c = engine.accelerando; c.barsPerStep = v; engine.updateAccelerando(c) }
                ), range: 1...16)
                Text("已演奏 \(engine.barCount) 小节 · 每 \(engine.accelerando.barsPerStep) 小节 +\(engine.accelerando.stepBPM)，上限 \(engine.accelerando.targetBPM) BPM")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func intStepper(title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        Stepper(value: value, in: range) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text("\(value.wrappedValue)").fontWeight(.semibold).monospacedDigit()
            }
        }
    }

    // MARK: 预设速度库
    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("速度术语预设").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(MetronomeTempoPreset.builtIns) { preset in presetCard(preset) }
                }
                .padding(.vertical, 2)
            }
            if !engine.customPresets.isEmpty {
                Text("我的预设").font(.subheadline).foregroundStyle(.secondary)
                ForEach(engine.customPresets) { preset in
                    HStack {
                        Button { engine.applyPreset(preset) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "music.note")
                                Text(preset.name)
                                Text("\(preset.bpm) BPM").foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Button(role: .destructive) { engine.deleteCustomPreset(preset) } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                    }
                    .font(.subheadline)
                }
            }
            HStack(spacing: 10) {
                TextField("预设名称（如：练习曲）", text: $newPresetName)
                    .textFieldStyle(.roundedBorder)
                Button {
                    engine.addCustomPreset(name: newPresetName)
                    newPresetName = ""
                } label: {
                    Text("保存").fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                .disabled(newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func presetCard(_ preset: MetronomeTempoPreset) -> some View {
        let selected = engine.bpm == preset.bpm
        return Button {
            withAnimation(.easeOut(duration: 0.15)) { engine.applyPreset(preset) }
        } label: {
            VStack(spacing: 3) {
                Text(preset.name).font(.subheadline).fontWeight(.semibold)
                Text("\(preset.bpm)").font(.caption).monospacedDigit()
                Text(preset.meaning).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(minWidth: 78)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(selected ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }
}

// MARK: - 自绘摆锤（Path + 旋转动画）
struct MetronomePendulumView: View {
    let angle: Double

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                pendulumRod
                    .rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: 1.0))
                    .animation(.easeInOut(duration: 0.18), value: angle)
            }
            .frame(height: 150)
            baseTrapezoid.frame(width: 200, height: 64)
        }
        .frame(width: 200, height: 214)
    }

    private var pendulumRod: some View {
        VStack(spacing: 2) {
            Circle().fill(Color.red).frame(width: 20, height: 20)
            Rectangle().fill(Color.red.opacity(0.9)).frame(width: 3, height: 110)
            Circle().fill(Color.blue).frame(width: 10, height: 10)
        }
        .frame(width: 34, height: 145, alignment: .bottom)
    }

    private var baseTrapezoid: some View {
        Path { path in
            path.move(to: CGPoint(x: 46, y: 64))
            path.addLine(to: CGPoint(x: 154, y: 64))
            path.addLine(to: CGPoint(x: 136, y: 2))
            path.addLine(to: CGPoint(x: 64, y: 2))
            path.closeSubpath()
        }
        .fill(LinearGradient(colors: [Color.brown.opacity(0.9), Color.orange.opacity(0.65)],
                             startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .center) {
            Path { path in
                path.move(to: CGPoint(x: 100, y: 56))
                path.addLine(to: CGPoint(x: 100, y: 14))
            }
            .stroke(Color.primary.opacity(0.35), lineWidth: 1.5)
        }
    }
}

#Preview {
    MetronomeView()
}
