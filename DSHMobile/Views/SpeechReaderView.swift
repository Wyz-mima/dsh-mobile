import SwiftUI
import Foundation
import UIKit

/// 长文本朗读器界面：无参初始化即可使用（SpeechReaderView()）。
struct SpeechReaderView: View {
    @StateObject private var core = SRReaderCore()

    var body: some View {
        NavigationStack {
            List {
                textSection
                voiceSection
                tuningSection
                playbackSection
                queueSection
                historySection
            }
            .navigationTitle("长文本朗读器")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                core.refreshVoices()
                core.rebuildQueue()
            }
            .onChange(of: core.inputText) { _, _ in
                core.rebuildQueue()
            }
            .alert(
                "提示",
                isPresented: Binding(
                    get: { core.lastMessage != nil },
                    set: { _ in core.lastMessage = nil }
                )
            ) {
                Button("好的", role: .cancel) {
                    core.lastMessage = nil
                }
            } message: {
                Text(core.lastMessage ?? "")
            }
        }
    }

    // MARK: - 文本输入

    private var textSection: some View {
        Section("朗读文本") {
            TextEditor(text: $core.inputText)
                .frame(height: 120)
            HStack(spacing: 12) {
                Button("粘贴") {
                    if let text = UIPasteboard.general.string {
                        core.inputText = text
                    } else {
                        core.lastMessage = "剪贴板中没有文本内容"
                    }
                }
                Button("示例文本") {
                    core.loadExample()
                }
                Button("清空") {
                    core.inputText = ""
                }
            }
            .buttonStyle(.bordered)
            Text("已自动分段：\(core.sentences.count) 句。按句号、问号、叹号、分号或换行切分。")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - 语音选择

    private var voiceSection: some View {
        Section("语音") {
            if core.availableVoices.isEmpty {
                Text("暂未获取到系统语音，请点击刷新；部分语音需要在系统设置中预先下载。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Picker("语音", selection: $core.selectedVoiceIdentifier) {
                    ForEach(core.availableVoices, id: \.identifier) { voice in
                        Text("\(voice.name)（\(voice.language)）").tag(voice.identifier)
                    }
                }
                .pickerStyle(.menu)
            }
            Button("刷新语音列表") {
                core.refreshVoices()
            }
        }
    }

    // MARK: - 语速与音调

    private var tuningSection: some View {
        Section("朗读参数") {
            HStack(spacing: 12) {
                Text("语速").frame(width: 40, alignment: .leading)
                Slider(value: $core.rate, in: 0.1...1.0, step: 0.05)
                Text(String(format: "%.2f", Double(core.rate)))
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
            }
            HStack(spacing: 12) {
                Text("音调").frame(width: 40, alignment: .leading)
                Slider(value: $core.pitch, in: 0.5...2.0, step: 0.05)
                Text(String(format: "%.2f", Double(core.pitch)))
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
            }
            Text("调节后从下一句开始生效，可以继续朗读或停止后重新开始。")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - 播放控制

    private var playbackSection: some View {
        Section("播放控制") {
            ProgressView(value: core.progress)
                .progressViewStyle(.linear)
            HStack(spacing: 16) {
                if core.playbackState == .playing {
                    Button {
                        core.pause()
                    } label: {
                        Label("暂停", systemImage: "pause.fill")
                    }
                } else {
                    Button {
                        core.play()
                    } label: {
                        Label(
                            core.playbackState == .paused ? "继续" : "播放",
                            systemImage: "play.fill"
                        )
                    }
                }

                Button {
                    core.stop()
                } label: {
                    Label("停止", systemImage: "stop.fill")
                }
                .disabled(core.playbackState == .idle)
            }
            .buttonStyle(.borderedProminent)

            Text("进度 \(Int(core.progress * 100))% · 状态：\(core.playbackState.rawValue) · 第 \(min(core.currentSentenceIndex + 1, core.sentences.count))/\(core.sentences.count) 句")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - 逐句队列（当前句高亮）

    private var queueSection: some View {
        Section("朗读队列（高亮当前句）") {
            if core.sentences.isEmpty {
                Text("暂无朗读队列，请输入或粘贴文本。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ForEach(core.sentences) { sentence in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(sentence.id + 1).")
                            .foregroundColor(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sentence.text)
                            if sentence.id == core.currentSentenceIndex && core.playbackState != .idle {
                                Text("正在朗读")
                                    .font(.caption2)
                                    .foregroundColor(.accentColor)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(
                        sentence.id == core.currentSentenceIndex && core.playbackState != .idle
                            ? Color.accentColor.opacity(0.12)
                            : Color.clear
                    )
                }
            }
        }
    }

    // MARK: - 朗读历史

    private var historySection: some View {
        Section("朗读历史") {
            if core.history.isEmpty {
                Text("暂无朗读历史。读完或停止后会在这里留下记录。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ForEach(core.history) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                            Spacer()
                            Text(item.completed ? "已完成" : "已停止")
                                .font(.caption)
                                .foregroundColor(item.completed ? .green : .orange)
                        }
                        Text(item.text)
                            .font(.caption)
                            .lineLimit(2)
                            .foregroundColor(.secondary)
                        HStack(spacing: 12) {
                            Text(item.voiceName)
                            Text("语速 \(String(format: "%.2f", item.rate))")
                            Text("音调 \(String(format: "%.2f", item.pitch))")
                        }
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        Button("载入这段文本") {
                            core.inputText = item.text
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 2)
                }
                .onDelete { offsets in
                    core.deleteHistory(at: offsets)
                }
            }
            Button("清空历史") {
                core.clearHistory()
            }
            .disabled(core.history.isEmpty)
        }
    }
}
