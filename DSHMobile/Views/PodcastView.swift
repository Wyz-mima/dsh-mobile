import SwiftUI
import Foundation

private func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "00:00" }
    let total = Int(seconds)
    return String(format: "%02d:%02d", total / 60, total % 60)
}

// MARK: - 音频播客盒主视图（无参构造）
struct PodcastView: View {
    @StateObject private var core = PodcastCore()
    @State private var urlInput: String = ""
    @State private var titleInput: String = ""
    @State private var authorInput: String = ""
    @State private var segment: Int = 0
    @State private var showClearConfirm: Bool = false
    @State private var showAdvanced: Bool = false
    @State private var addMessage: String = ""

    private let rates: [Double] = [0.75, 1.0, 1.25, 1.5, 2.0]
    private let sleepOptions: [Int] = [15, 30, 45, 60]

    private var currentTrack: PodcastTrack? {
        guard core.queue.indices.contains(core.currentIndex) else { return nil }
        return core.queue[core.currentIndex]
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    nowPlayingCard
                } header: {
                    Text("正在播放")
                }

                Section {
                    addAudioRow
                } header: {
                    Text("添加音频")
                }

                Section {
                    Picker("列表", selection: $segment) {
                        Text("播放队列").tag(0)
                        Text("最近播放").tag(1)
                        Text("示例曲目").tag(2)
                    }
                    .pickerStyle(.segmented)
                }

                if segment == 0 {
                    queueSection
                } else if segment == 1 {
                    historySection
                } else {
                    sampleSection
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.96, green: 0.95, blue: 0.99),
                             Color(red: 0.92, green: 0.96, blue: 0.98)],
                    startPoint: .top, endPoint: .bottom
                )
                .ignoresSafeArea()
            )
            .navigationTitle("音频播客盒")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("清空播放队列", role: .destructive) { showClearConfirm = true }
                        Button("取消睡眠定时") { core.cancelSleepTimer() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .alert("清空播放队列？", isPresented: $showClearConfirm) {
                Button("清空", role: .destructive) { core.clearQueue() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("队列中的曲目将被移除，播放历史会保留。")
            }
            .alert("提示", isPresented: Binding(
                get: { core.errorMessage != nil },
                set: { if !$0 { core.errorMessage = nil } }
            )) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(core.errorMessage ?? "")
            }
        }
    }

    // MARK: - 播放卡片
    private var nowPlayingCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    LinearGradient(
                        colors: [Color.purple.opacity(0.85), Color.blue.opacity(0.65)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 16))

                VStack(alignment: .leading, spacing: 6) {
                    Text(currentTrack?.title ?? "还没有播放的曲目")
                        .font(.headline)
                        .lineLimit(2)
                    Text(currentTrack?.author ?? "从下方队列或示例中选择一首开始吧")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if core.sleepRemaining > 0 {
                        HStack(spacing: 6) {
                            Image(systemName: "moon.zzz.fill")
                            Text("睡眠剩余 \(formatTime(Double(core.sleepRemaining)))")
                            Button("取消") { core.cancelSleepTimer() }
                                .font(.caption)
                        }
                        .font(.caption)
                        .foregroundStyle(.indigo)
                    }
                }
                Spacer(minLength: 0)
            }

            VStack(spacing: 4) {
                Slider(
                    value: Binding(
                        get: { core.currentTime },
                        set: { core.seek(to: $0) }
                    ),
                    in: 0...max(core.duration, 1)
                )
                .tint(.purple)
                .disabled(core.duration <= 0)
                HStack {
                    Text(formatTime(core.currentTime))
                    Spacer()
                    Text(formatTime(core.duration))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 22) {
                Button { core.previous() } label: {
                    Image(systemName: "backward.fill").font(.title2)
                }
                Button { core.togglePlayPause() } label: {
                    ZStack {
                        Circle().fill(Color.purple).frame(width: 54, height: 54)
                        Image(systemName: core.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .offset(x: core.isPlaying ? 0 : 2)
                    }
                }
                .animation(.spring(response: 0.3), value: core.isPlaying)
                Button { core.next() } label: {
                    Image(systemName: "forward.fill").font(.title2)
                }
            }
            .foregroundStyle(.primary)

            HStack(spacing: 12) {
                Menu {
                    ForEach(rates, id: \.self) { item in
                        Button {
                            core.setRate(Float(item))
                        } label: {
                            HStack {
                                Text(item == 1.0 ? "正常速度" : "\(item) 倍速")
                                if core.rate == Float(item) {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label(rateText(core.rate), systemImage: "speedometer")
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.purple.opacity(0.12), in: Capsule())
                }

                Menu {
                    ForEach(sleepOptions, id: \.self) { minutes in
                        Button("\(minutes) 分钟后暂停") {
                            core.startSleepTimer(minutes: minutes)
                        }
                    }
                    Button("取消睡眠定时") { core.cancelSleepTimer() }
                } label: {
                    Label("睡眠定时", systemImage: "moon.circle")
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.indigo.opacity(0.12), in: Capsule())
                }
                Spacer()
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(.ultraThinMaterial)
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        .listRowBackground(Color.clear)
    }

    // MARK: - 添加音频
    private var addAudioRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "link")
                    .foregroundStyle(.purple)
                TextField("输入音频 URL 链接", text: $urlInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
            }
            DisclosureGroup("更多选项（标题 / 作者）", isExpanded: $showAdvanced) {
                TextField("标题（可选）", text: $titleInput)
                    .textFieldStyle(.roundedBorder)
                TextField("作者（可选）", text: $authorInput)
                    .textFieldStyle(.roundedBorder)
            }
            .font(.subheadline)
            HStack {
                Button {
                    addMessage = core.addTrack(title: titleInput, author: authorInput,
                                               urlString: urlInput) ?? "已添加到播放队列"
                    if addMessage.hasPrefix("已添加") {
                        urlInput = ""
                        titleInput = ""
                        authorInput = ""
                    }
                } label: {
                    Label("添加到队列", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                if !addMessage.isEmpty {
                    Text(addMessage)
                        .font(.caption)
                        .foregroundStyle(addMessage.hasPrefix("已添加") ? Color.green : Color.red)
                }
            }
        }
        .padding(12)
        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        .listRowBackground(Color.clear)
    }

    // MARK: - 播放队列
    private var queueSection: some View {
        Section {
            if core.queue.isEmpty {
                Text("队列为空，可添加链接或从示例曲目中加入。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.queue) { track in
                    HStack(spacing: 10) {
                        Image(systemName: currentTrack?.id == track.id && core.isPlaying
                              ? "waveform" : "music.note")
                            .foregroundStyle(currentTrack?.id == track.id ? Color.purple : Color.secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(track.title).font(.subheadline.weight(.medium))
                            Text("\(track.author) · \(track.durationHint)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { core.play(track: track) } label: {
                            Image(systemName: "play.circle")
                                .foregroundStyle(.purple)
                        }
                        .buttonStyle(.borderless)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { core.play(track: track) }
                }
                .onDelete(perform: core.removeQueue)
            }
        } header: {
            HStack {
                Text("播放队列（\(core.queue.count)）")
                Spacer()
                if !core.queue.isEmpty {
                    Button("清空") { showClearConfirm = true }
                        .font(.caption)
                }
            }
        } footer: {
            Text("向左滑动可删除单首曲目。")
        }
    }

    // MARK: - 最近播放
    private var historySection: some View {
        Section {
            if core.history.isEmpty {
                Text("还没有播放记录。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.history) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.subheadline.weight(.medium))
                        Text("\(item.author) · \(relativeDate(item.playedDate))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onDelete(perform: core.removeHistory)
            }
        } header: {
            HStack {
                Text("最近播放")
                Spacer()
                if !core.history.isEmpty {
                    Button("清空") { core.clearHistory() }
                        .font(.caption)
                }
            }
        }
    }

    // MARK: - 示例曲目
    private var sampleSection: some View {
        Section {
            ForEach(PodcastCore.samples) { track in
                HStack(spacing: 10) {
                    Image(systemName: "waveform.circle")
                        .foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title).font(.subheadline.weight(.medium))
                        Text("\(track.author) · \(track.durationHint)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { core.addSample(track) } label: {
                        Image(systemName: "plus.circle")
                            .foregroundStyle(.purple)
                    }
                    .buttonStyle(.borderless)
                }
            }
        } header: {
            Text("内置示例曲目")
        } footer: {
            Text("示例来自公开测试音频，播放失败时会给出提示。")
        }
    }

    // MARK: - 小工具
    private func rateText(_ value: Float) -> String {
        if value == 1.0 { return "正常速度" }
        return "\(value) 倍速"
    }

    private func relativeDate(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
