//
//  VoiceTuneLabView.swift
//  DSHMobile · round11 batch2 · 多模态 / 语音
//  语音朗读参数实验室界面：文本输入、参数滑块、声音选择、朗读队列与高亮跟踪。
//  纯 SwiftUI，系统能力经 Core 封装，本文件不含任何权限请求。
//

import SwiftUI
import Foundation

struct VoiceTuneLabView: View {
    @StateObject private var core = VoiceTuneLabCore()
    @State private var presetName: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    statusBanner
                    inputCard
                    trackingCard
                    waveformCard
                    parametersCard
                    voiceCard
                    transportCard
                    presetsCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("语音调音台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存配置") { core.saveCurrentSettings() }
                }
            }
        }
        .onAppear { core.refreshVoices() }
    }

    // MARK: 顶部状态横幅
    @ViewBuilder
    private var statusBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: core.isDemoMode ? "waveform.path.ecg" : "waveform")
                .font(.title3).foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text(core.isDemoMode ? "演示模式" : "系统语音引擎")
                    .font(.headline).foregroundStyle(.white)
                Text(core.statusMessage)
                    .font(.caption).foregroundStyle(.white.opacity(0.85))
            }
            Spacer()
            if core.isSpeaking { ProgressView().tint(.white) }
        }
        .padding(14)
        .background(LinearGradient(colors: core.isDemoMode ? [.orange, .pink] : [.blue, .purple],
                                   startPoint: .leading, endPoint: .trailing))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 文本输入
    @ViewBuilder
    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("朗读文本", systemImage: "doc.text").font(.headline)
            TextEditor(text: $core.text)
                .frame(minHeight: 110)
                .padding(8)
                .background(Color(.tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text("\(core.text.count) 字符 · 自动断句为 \(core.segmentCount) 段朗读队列")
                .font(.caption).foregroundStyle(.secondary)
        }
        .voiceTuneLabCard()
    }

    // MARK: 高亮跟随
    @ViewBuilder
    private var trackingCard: some View {
        let parts = core.highlightParts
        VStack(alignment: .leading, spacing: 10) {
            Label("朗读跟踪", systemImage: "text.cursor").font(.headline)
            Group {
                Text(parts.before)
                    + Text(parts.current).foregroundColor(.orange).bold().underline()
                    + Text(parts.after)
            }
            .font(.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(.easeInOut(duration: 0.15), value: core.highlightLocation)
        }
        .voiceTuneLabCard()
    }

    // MARK: 参数波形（Canvas 只画路径，不画文字）
    @ViewBuilder
    private var waveformCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("参数波形", systemImage: "waveform.path").font(.headline)
            VoiceTuneLabWaveform(volume: core.volume, pitch: core.pitchMultiplier,
                                 rate: core.rateMultiplier, active: core.isSpeaking)
                .frame(height: 88)
        }
        .voiceTuneLabCard()
    }

    // MARK: 调音参数
    @ViewBuilder
    private var parametersCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("调音参数", systemImage: "slider.horizontal.3").font(.headline)
            VoiceTuneLabSlider(title: "语速", systemImage: "speedometer",
                               value: $core.rateMultiplier, range: 0.5...2.0,
                               format: "%.2fx", tint: .blue)
            VoiceTuneLabSlider(title: "音调", systemImage: "music.note",
                               value: $core.pitchMultiplier, range: 0.5...2.0,
                               format: "%.2fx", tint: .purple)
            VoiceTuneLabSlider(title: "音量", systemImage: "speaker.wave.2",
                               value: $core.volume, range: 0.0...1.0,
                               format: "%.0f%%", tint: .green)
            VoiceTuneLabSlider(title: "停顿", systemImage: "pause.circle",
                               value: $core.pauseScale, range: 0.0...3.0,
                               format: "%.1f 倍", tint: .orange)
            Button("恢复默认参数") { core.resetToDefaults() }
                .font(.caption).foregroundStyle(.secondary)
        }
        .voiceTuneLabCard()
    }

    // MARK: 声音选择
    @ViewBuilder
    private var voiceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("声音", systemImage: "person.wave.2").font(.headline)
            Picker("选择声音", selection: $core.selectedVoiceIdentifier) {
                ForEach(core.availableVoices) { voice in
                    Text("\(voice.displayName) · \(voice.language)").tag(voice.identifier)
                }
            }
            .pickerStyle(.menu)
            Text(core.isDemoMode
                 ? "当前为演示声音：参数界面与高亮跟踪均可正常使用，无需任何权限。"
                 : "共 \(core.availableVoices.count) 个系统声音可用，切换后重新朗读即可生效。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .voiceTuneLabCard()
    }

    // MARK: 播放控制
    @ViewBuilder
    private var transportCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                Button {
                    if core.isSpeaking { core.stop() } else { core.speak() }
                } label: {
                    Label(core.isSpeaking ? "停止" : "开始朗读",
                          systemImage: core.isSpeaking ? "stop.circle.fill" : "play.circle.fill")
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(core.isSpeaking ? .red : .blue)
                Button {
                    core.togglePauseResume()
                } label: {
                    Image(systemName: core.isPaused ? "play.circle" : "pause.circle").font(.title2)
                }
                .buttonStyle(.bordered)
                .disabled(!core.isSpeaking)
            }
            Text(core.isDemoMode
                 ? "演示模式以本地定时器模拟朗读进度，无需联网与麦克风权限。"
                 : "系统 TTS 在设备本地合成，无需联网与麦克风权限。")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .voiceTuneLabCard()
    }

    // MARK: 本地方案管理
    @ViewBuilder
    private var presetsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("我的方案", systemImage: "square.stack.3d.up").font(.headline)
            HStack {
                TextField("方案名称", text: $presetName).textFieldStyle(.roundedBorder)
                Button("保存") {
                    core.savePreset(named: presetName)
                    presetName = ""
                }
                .buttonStyle(.borderedProminent).tint(.purple)
            }
            if core.presets.isEmpty {
                Text("还没有保存的方案。调好参数后点“保存”即可创建。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(core.presets) { preset in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.name).font(.subheadline.weight(.semibold))
                            Text("语速 \(String(format: "%.2f", preset.rateMultiplier))x · 音调 \(String(format: "%.2f", preset.pitchMultiplier))x · 音量 \(String(format: "%.0f", preset.volume * 100))%")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button("应用") { core.applyPreset(preset) }
                            .font(.caption).buttonStyle(.bordered)
                        Button {
                            if let index = core.presets.firstIndex(where: { $0.id == preset.id }) {
                                core.deletePresets(at: IndexSet(integer: index))
                            }
                        } label: {
                            Image(systemName: "trash").font(.caption).foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .voiceTuneLabCard()
    }
}

// MARK: - 可复用子视图（均带模块前缀）

private struct VoiceTuneLabSlider: View {
    let title: String
    let systemImage: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let format: String
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: systemImage).font(.subheadline.weight(.medium))
                Spacer()
                Text(String(format: format, value))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(tint)
            }
            Slider(value: $value, in: range).tint(tint)
        }
    }
}

/// 参数波形：Canvas 只画正弦路径；文字标题一律用 SwiftUI Text 叠加
private struct VoiceTuneLabWaveform: View {
    let volume: Float
    let pitch: Float
    let rate: Float
    let active: Bool
    var body: some View {
        Canvas { context, size in
            let midY = size.height / 2
            let steps = 80
            let amplitude = size.height * 0.38 * CGFloat(max(0.05, volume))
            let frequency = 2.0 + CGFloat(pitch) * 2.5 + CGFloat(rate) * 0.8
            var path = Path()
            for i in 0...steps {
                let x = size.width * CGFloat(i) / CGFloat(steps)
                let phase = CGFloat(i) / CGFloat(steps) * frequency * CGFloat.pi * 2
                let envelope = 0.35 + 0.65 * abs(sin(phase * 0.15))
                let y = midY + sin(phase) * amplitude * envelope
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(active ? Color.green : Color.blue), lineWidth: 2.5)
        }
        .background(Color(.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

private struct VoiceTuneLabCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

private extension View {
    func voiceTuneLabCard() -> some View { modifier(VoiceTuneLabCardModifier()) }
}
