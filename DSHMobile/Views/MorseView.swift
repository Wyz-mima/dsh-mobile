import SwiftUI
import UIKit

// MARK: - 主视图

struct MorseView: View {
    private enum Mode: String, CaseIterable {
        case encode = "文本转摩斯"
        case decode = "摩斯转文本"
    }

    @State private var mode: Mode = .encode
    @State private var inputText = ""
    @State private var morseResult = ""
    @State private var decodeInput = ""
    @State private var decodedResult = ""
    @State private var wpm: Double = 15
    @State private var history: [MorseHistoryItem] = []
    @State private var showReference = false
    @State private var copyMessage = ""

    @State private var beats: [MorseBeat] = []
    @State private var beatIndex = 0
    @State private var isPlaying = false
    @State private var dotActive = false
    @State private var timer: Timer?

    private let core = MorseCore.shared
    init() {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    modeSwitch
                    if mode == .encode { encodeSection } else { decodeSection }
                    playerCard
                    historySection
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("摩斯电码工具")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("对照表") { showReference = true }
                }
            }
            .sheet(isPresented: $showReference) { MorseReferenceView() }
            .onAppear { history = core.loadHistory() }
            .onDisappear { stopPlayback() }
        }
    }

    private var modeSwitch: some View {
        Picker("模式", selection: $mode) {
            ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .onChange(of: mode) { _, _ in stopPlayback() }
    }

    private var encodeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("文本 → 摩斯码", systemImage: "textformat")
            Text("支持 A-Z、0-9 及常见标点；字母间以空格分隔，单词间以 / 分隔。")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $inputText)
                .frame(minHeight: 90)
                .padding(6)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.2), lineWidth: 1))
            HStack {
                Button("生成摩斯码") {
                    morseResult = core.encode(inputText)
                    if !morseResult.isEmpty {
                        history = core.addHistory(type: .encode, input: inputText, output: morseResult)
                    }
                    stopPlayback()
                }
                .buttonStyle(.borderedProminent)
                Button("清空") { inputText = ""; morseResult = ""; stopPlayback() }
                    .buttonStyle(.bordered)
            }
            if !morseResult.isEmpty {
                resultCard(title: "摩斯码结果", content: morseResult)
                HStack {
                    Button("复制") { UIPasteboard.general.string = morseResult; copyMessage = "已复制到剪贴板" }
                        .buttonStyle(.bordered)
                    Button(isPlaying ? "停止播放" : "播放节奏") {
                        if isPlaying { stopPlayback() } else { startPlayback(code: morseResult) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                if !copyMessage.isEmpty { Text(copyMessage).font(.caption2).foregroundStyle(.green) }
            }
        }
        .padding()
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var decodeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("摩斯码 → 文本", systemImage: "waveform.path.ecg")
            Text("点用 . ，划用 - ；字母之间空格，单词之间用 / 。")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $decodeInput)
                .frame(minHeight: 90)
                .padding(6)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.2), lineWidth: 1))
            HStack {
                Button("解码文本") {
                    decodedResult = core.decode(decodeInput)
                    if !decodedResult.isEmpty {
                        history = core.addHistory(type: .decode, input: decodeInput, output: decodedResult)
                    }
                }
                .buttonStyle(.borderedProminent)
                Button("清空") { decodeInput = ""; decodedResult = "" }
                    .buttonStyle(.bordered)
            }
            if !decodedResult.isEmpty {
                resultCard(title: "解码结果", content: decodedResult)
                Button("复制结果") { UIPasteboard.general.string = decodedResult; copyMessage = "已复制到剪贴板" }
                    .buttonStyle(.bordered)
                if !copyMessage.isEmpty { Text(copyMessage).font(.caption2).foregroundStyle(.green) }
            }
        }
        .padding()
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var playerCard: some View {
        VStack(spacing: 14) {
            HStack {
                sectionHeader("节奏播放器", systemImage: "speaker.wave.2")
                Spacer()
                Text("\(Int(wpm)) WPM").font(.caption.weight(.semibold)).foregroundStyle(.blue)
            }
            Slider(value: $wpm, in: 5...30, step: 1).tint(.blue)
            HStack(spacing: 16) {
                ZStack {
                    Circle().fill(dotActive ? Color.yellow : Color.gray.opacity(0.25))
                        .frame(width: 56, height: 56)
                        .scaleEffect(dotActive ? 1.15 : 1.0)
                        .animation(.spring(response: 0.12, dampingFraction: 0.5), value: dotActive)
                    Circle().stroke(Color.white.opacity(0.6), lineWidth: 2).frame(width: 56, height: 56)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(dotActive ? "信号中 · 视觉闪烁" : "待机").font(.subheadline.weight(.medium))
                    Text("短点轻震，长划重震；速度可调。").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            if isPlaying { Button("停止播放") { stopPlayback() }.buttonStyle(.bordered) }
        }
        .padding()
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionHeader("历史记录", systemImage: "clock.arrow.circlepath")
                Spacer()
                if !history.isEmpty {
                    Button("清空") { core.clearHistory(); history = [] }.font(.caption)
                }
            }
            if history.isEmpty {
                Text("暂无记录，编码或解码后会自动保存。").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(history) { historyRow($0) }
            }
        }
        .padding()
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func historyRow(_ item: MorseHistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.type.rawValue).font(.caption.weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(item.type == .encode ? Color.blue : Color.green)
                    .clipShape(Capsule())
                Spacer()
                Text(item.date, style: .time).font(.caption2).foregroundStyle(.secondary)
            }
            Text(item.input).font(.subheadline).lineLimit(2)
            Text(item.output).font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary).lineLimit(2)
            Button("回填") {
                if item.type == .encode {
                    mode = .encode; inputText = item.input; morseResult = item.output
                } else {
                    mode = .decode; decodeInput = item.input; decodedResult = item.output
                }
                stopPlayback()
            }
            .font(.caption).buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func sectionHeader(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(.blue)
            Text(title).font(.headline)
        }
    }

    @ViewBuilder
    private func resultCard(title: String, content: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(content).font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding()
        .background(LinearGradient(colors: [Color.blue.opacity(0.12), Color.purple.opacity(0.12)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var cardBackground: some View {
        LinearGradient(colors: [Color(.secondarySystemBackground), Color(.systemBackground)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func startPlayback(code: String) {
        guard !code.isEmpty else { return }
        stopPlayback()
        beats = core.beats(for: code, wpm: Int(wpm))
        beatIndex = 0
        isPlaying = true
        scheduleNextBeat()
    }

    /// 一次性 Timer 串联节拍：触发当前节拍后等待其时长，再推进索引。
    private func scheduleNextBeat() {
        guard isPlaying, beatIndex < beats.count else { stopPlayback(); return }
        let beat = beats[beatIndex]
        beatIndex += 1
        dotActive = beat.isSignal
        if beat.isSignal {
            let style: UIImpactFeedbackGenerator.FeedbackStyle = beat.isDash ? .heavy : .light
            UIImpactFeedbackGenerator(style: style).impactOccurred()
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: max(0.01, beat.duration), repeats: false) { [weak self] _ in
            DispatchQueue.main.async { self?.scheduleNextBeat() }
        }
    }

    private func stopPlayback() {
        timer?.invalidate()
        timer = nil
        isPlaying = false
        beatIndex = 0
        dotActive = false
    }
}

// MARK: - 对照表

struct MorseReferenceView: View {
    private let core = MorseCore.shared
    private let columns = [GridItem(.adaptive(minimum: 92), spacing: 10)]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(sortedChars, id: \.self) { ch in
                        VStack(spacing: 4) {
                            Text(String(ch)).font(.title3.weight(.bold))
                            Text(core.morseMap[ch] ?? "")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.blue)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("摩斯码对照表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var sortedChars: [Character] {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let digits = Array("0123456789")
        let punct = core.morseMap.keys.filter { !$0.isLetter && !$0.isNumber }.sorted()
        return letters + digits + punct
    }
}
