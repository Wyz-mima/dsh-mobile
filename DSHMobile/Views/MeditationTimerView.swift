import SwiftUI
import Foundation

// MARK: - 唯一命名颜色扩展（避免与其他模块的 init(hex:) 冲突）

private extension Color {
    init(meditationHex hex: String) {
        let raw = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: raw).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - 主界面

struct MeditationTimerView: View {

    @StateObject private var core = MeditationTimerCore.shared

    @State private var selectedTab = 0
    @State private var moodDraft: MeditationTimerMood = .calm
    @State private var noteDraft = ""
    @State private var editingSessionID: UUID?
    @State private var showEditSheet = false
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("分页", selection: $selectedTab) {
                    Text("计时").tag(0)
                    Text("统计").tag(1)
                    Text("历史").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.top, 8)

                Group {
                    switch selectedTab {
                    case 0:
                        timerTab
                    case 1:
                        statsTab
                    default:
                        historyTab
                    }
                }
            }
            .navigationTitle("正念冥想")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $core.showingCompletion) {
                completionSheet
            }
            .sheet(isPresented: $showEditSheet) {
                editSheet
            }
            .alert("清空历史", isPresented: $showClearConfirm) {
                Button("清空", role: .destructive) {
                    core.clearAllSessions()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将删除全部冥想会话记录，此操作不可撤销。")
            }
        }
    }

    // MARK: - 计时页

    private var timerTab: some View {
        ScrollView {
            VStack(spacing: 22) {
                overviewStrip
                presetStrip
                if core.settings.selectedPresetID == "custom" {
                    customDurationCard
                }
                timerRing
                controlRow
                breathPatternCard
                toneCard
                guideOptionsCard
            }
            .padding(.bottom, 32)
        }
    }

    private var overviewStrip: some View {
        HStack(spacing: 12) {
            overviewCell(
                title: "连续天数",
                value: "\(core.currentStreak)",
                unit: "天",
                symbol: "flame.fill",
                color: Color(meditationHex: "D49B6C")
            )
            overviewCell(
                title: "今日冥想",
                value: "\(core.todayMinutes)",
                unit: "分钟",
                symbol: "sun.max.fill",
                color: Color(meditationHex: "5E9E8B")
            )
            overviewCell(
                title: "累计次数",
                value: "\(core.totalSessions)",
                unit: "次",
                symbol: "checkmark.circle.fill",
                color: Color(meditationHex: "6C8EBF")
            )
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    private func overviewCell(title: String, value: String, unit: String, symbol: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(color)
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var presetStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("选择时长")
                .font(.headline)
                .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(core.presets) { preset in
                        presetCard(preset)
                    }
                    customPresetCard
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 2)
            }
        }
    }

    private func presetCard(_ preset: MeditationTimerPreset) -> some View {
        let selected = core.settings.selectedPresetID == preset.id
        let accent = Color(meditationHex: preset.tintHex)
        return Button {
            core.selectPreset(id: preset.id)
        } label: {
            VStack(spacing: 8) {
                Image(systemName: preset.symbol)
                    .font(.system(size: 22, weight: .semibold))
                Text("\(preset.minutes)")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("分钟")
                    .font(.caption2)
                Text(preset.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 92, height: 116)
            .foregroundStyle(selected ? accent : Color.secondary)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(accent.opacity(selected ? 0.18 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(accent.opacity(selected ? 0.9 : 0.15), lineWidth: selected ? 2 : 1)
            )
            .opacity(core.isIdle ? 1 : 0.55)
        }
        .buttonStyle(.plain)
        .disabled(!core.isIdle)
    }

    private var customPresetCard: some View {
        let selected = core.settings.selectedPresetID == "custom"
        let accent = Color(meditationHex: "6C8EBF")
        return Button {
            core.selectPreset(id: "custom")
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 22, weight: .semibold))
                Text("\(core.settings.customMinutes)")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("分钟")
                    .font(.caption2)
                Text("自定义")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 92, height: 116)
            .foregroundStyle(selected ? accent : Color.secondary)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(accent.opacity(selected ? 0.18 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(accent.opacity(selected ? 0.9 : 0.15), lineWidth: selected ? 2 : 1)
            )
            .opacity(core.isIdle ? 1 : 0.55)
        }
        .buttonStyle(.plain)
        .disabled(!core.isIdle)
    }

    private var customDurationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("自定义时长")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(core.settings.customMinutes) 分钟")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color(meditationHex: "6C8EBF"))
            }
            Slider(
                value: Binding(
                    get: { Double(core.settings.customMinutes) },
                    set: { core.setCustomMinutes(Int($0)) }
                ),
                in: 1...180,
                step: 1
            )
            .tint(Color(meditationHex: "6C8EBF"))
            .disabled(!core.isIdle)
            Text("范围 1–180 分钟，计时中不可修改")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 20)
    }

    private var timerRing: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.08), lineWidth: 14)

            Circle()
                .trim(from: 0, to: CGFloat(core.progressFraction))
                .stroke(
                    LinearGradient(
                        colors: [tintColor, tintColor.opacity(0.45)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    style: StrokeStyle(lineWidth: 14, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.2), value: core.progressFraction)

            if core.settings.guideEnabled {
                Circle()
                    .fill(tintColor.opacity(0.16))
                    .scaleEffect(guideScale)
                    .animation(.easeInOut(duration: 0.25), value: core.breathPhase)
                    .animation(.linear(duration: 0.1), value: core.breathPhaseProgress)

                Circle()
                    .stroke(tintColor.opacity(0.55), lineWidth: 2)
                    .scaleEffect(guideScale)
                    .animation(.easeInOut(duration: 0.25), value: core.breathPhase)
                    .animation(.linear(duration: 0.1), value: core.breathPhaseProgress)
            }

            VStack(spacing: 6) {
                Text(formatTime(core.remainingSeconds))
                    .font(.system(size: 46, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                if core.settings.guideEnabled {
                    Label(core.breathPhase.rawValue, systemImage: core.breathPhase.symbol)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(tintColor)
                    Text("\(core.breathPhaseRemaining) 秒")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if core.isIdle {
                    Text("准备就绪")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 264, height: 264)
    }

    private var controlRow: some View {
        HStack(spacing: 22) {
            Button {
                core.reset()
            } label: {
                Image(systemName: "arrow.counterclockwise.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Color.secondary)
            }
            .buttonStyle(.plain)
            .disabled(core.isIdle)
            .opacity(core.isIdle ? 0.35 : 1)

            Button {
                if core.isRunning && !core.isPaused {
                    core.pause()
                } else if core.isPaused {
                    core.resume()
                } else {
                    core.start()
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(tintColor)
                        .frame(width: 78, height: 78)
                    Image(systemName: mainControlSymbol)
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)

            Button {
                core.finishSession()
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Color(meditationHex: "5E9E8B"))
            }
            .buttonStyle(.plain)
            .disabled(core.isIdle)
            .opacity(core.isIdle ? 0.35 : 1)
        }
    }

    private var mainControlSymbol: String {
        if core.isRunning && !core.isPaused { return "pause.fill" }
        if core.isPaused { return "play.fill" }
        return "play.fill"
    }

    private var breathPatternCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("呼吸节奏引导", systemImage: "wind")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(core.currentPattern?.summary ?? "")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Picker("呼吸节奏", selection: Binding(
                get: { core.settings.breathPatternID },
                set: { core.selectBreathPattern(id: $0) }
            )) {
                ForEach(core.breathPatterns) { pattern in
                    Text("\(pattern.name) · \(pattern.summary)").tag(pattern.id)
                }
            }
            .pickerStyle(.menu)
            if let pattern = core.currentPattern {
                Text(pattern.desc)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 20)
    }

    private var toneCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(
                get: { core.settings.toneEnabled },
                set: { core.setToneEnabled($0) }
            )) {
                Label("背景音", systemImage: "speaker.wave.2")
                    .font(.subheadline.weight(.semibold))
            }
            if core.settings.toneEnabled {
                Picker("音色", selection: Binding(
                    get: { core.settings.toneKind },
                    set: { core.setToneKind($0) }
                )) {
                    ForEach(MeditationTimerToneKind.allCases) { kind in
                        Label(kind.rawValue, systemImage: kind.symbol).tag(kind)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Image(systemName: "speaker.fill")
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { core.settings.toneVolume },
                            set: { core.setToneVolume($0) }
                        ),
                        in: 0...1
                    )
                    Image(systemName: "speaker.wave.3.fill")
                        .foregroundStyle(.secondary)
                }
                Text("本地生成音色，开始与暂停时自动淡入淡出")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 20)
    }

    private var guideOptionsCard: some View {
        VStack(spacing: 4) {
            Toggle(isOn: Binding(
                get: { core.settings.guideEnabled },
                set: { core.setGuideEnabled($0) }
            )) {
                Label("呼吸动画引导", systemImage: "circle.circle")
            }
            Toggle(isOn: Binding(
                get: { core.settings.hapticsEnabled },
                set: { core.setHapticsEnabled($0) }
            )) {
                Label("阶段切换触感", systemImage: "hand.tap")
            }
        }
        .font(.subheadline)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 20)
    }

    // MARK: - 统计页

    private var statsTab: some View {
        ScrollView {
            VStack(spacing: 18) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    statCard(title: "累计时长", value: "\(core.totalMinutes)", unit: "分钟", symbol: "clock.fill",
                             color: Color(meditationHex: "6C8EBF"))
                    statCard(title: "平均时长", value: "\(core.averageMinutes)", unit: "分钟", symbol: "chart.bar.fill",
                             color: Color(meditationHex: "5E9E8B"))
                    statCard(title: "当前连续", value: "\(core.currentStreak)", unit: "天", symbol: "flame.fill",
                             color: Color(meditationHex: "D49B6C"))
                    statCard(title: "最长连续", value: "\(core.longestStreak)", unit: "天", symbol: "trophy.fill",
                             color: Color(meditationHex: "BF8E6C"))
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)

                moodDistributionCard
            }
            .padding(.bottom, 32)
        }
    }

    private func statCard(title: String, value: String, unit: String, symbol: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(color)
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var moodDistributionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("心情分布")
                .font(.headline)
            if core.totalSessions == 0 {
                Text("完成一次冥想后，这里会显示心情分布。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
            } else {
                ForEach(MeditationTimerMood.allCases) { mood in
                    moodBar(mood)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 20)
    }

    private func moodBar(_ mood: MeditationTimerMood) -> some View {
        let count = core.moodCount(for: mood)
        let ratio = core.totalSessions > 0 ? Double(count) / Double(core.totalSessions) : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(mood.rawValue, systemImage: mood.symbol)
                    .font(.caption)
                    .foregroundStyle(Color(meditationHex: mood.tintHex))
                Spacer()
                Text("\(count) 次 · \(Int(ratio * 100))%")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(Color(meditationHex: mood.tintHex))
                        .frame(width: geo.size.width * CGFloat(ratio))
                }
            }
            .frame(height: 8)
        }
    }

    // MARK: - 历史页

    private var historyTab: some View {
        List {
            Section {
                if core.sessions.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "figure.mind.and.body")
                            .font(.system(size: 36))
                            .foregroundStyle(.secondary)
                        Text("还没有冥想记录")
                            .font(.subheadline)
                        Text("完成一次计时后即可在此回顾")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                } else {
                    ForEach(core.sessions) { session in
                        sessionRow(session)
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            core.deleteSession(id: core.sessions[index].id)
                        }
                    }
                }
            } header: {
                Text("共 \(core.totalSessions) 次 · \(core.totalMinutes) 分钟")
            } footer: {
                Text("左右滑动可删除单条记录，点击心情标签可修改。")
            }

            if !core.sessions.isEmpty {
                Section {
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        HStack {
                            Spacer()
                            Text("清空全部记录")
                            Spacer()
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func sessionRow(_ session: MeditationTimerSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(session.presetName)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(formatDate(session.completedAt))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                Label("\(session.actualSeconds / 60) 分钟", systemImage: "clock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let tone = session.toneKind {
                    Label(tone.rawValue, systemImage: tone.symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !session.breathPatternName.isEmpty {
                    Label(session.breathPatternName, systemImage: "wind")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Button {
                    editingSessionID = session.id
                    moodDraft = session.mood
                    noteDraft = session.note
                    showEditSheet = true
                } label: {
                    Label(session.mood.rawValue, systemImage: session.mood.symbol)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill(Color(meditationHex: session.mood.tintHex).opacity(0.16))
                        )
                        .foregroundStyle(Color(meditationHex: session.mood.tintHex))
                }
                .buttonStyle(.plain)
                if !session.note.isEmpty {
                    Text(session.note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - 心情记录弹层

    private var completionSheet: some View {
        moodEditor(
            title: "冥想完成",
            subtitle: "为这次练习记录一下心情",
            confirmTitle: "保存记录"
        ) {
            core.updateLastSession(mood: moodDraft, note: noteDraft)
            core.showingCompletion = false
            noteDraft = ""
        }
        .onAppear {
            moodDraft = .calm
            noteDraft = ""
        }
    }

    private var editSheet: some View {
        moodEditor(
            title: "修改心情",
            subtitle: "更新这条冥想记录的感受与备注",
            confirmTitle: "保存修改"
        ) {
            if let id = editingSessionID {
                core.updateSession(id: id, mood: moodDraft, note: noteDraft)
            }
            showEditSheet = false
            editingSessionID = nil
        }
    }

    private func moodEditor(title: String, subtitle: String, confirmTitle: String, onSave: @escaping () -> Void) -> some View {
        VStack(spacing: 18) {
            VStack(spacing: 4) {
                Image(systemName: "figure.mind.and.body")
                    .font(.system(size: 34))
                    .foregroundStyle(Color(meditationHex: "5E9E8B"))
                Text(title)
                    .font(.title2.weight(.bold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 78))], spacing: 14) {
                ForEach(MeditationTimerMood.allCases) { mood in
                    Button {
                        moodDraft = mood
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: mood.symbol)
                                .font(.system(size: 22))
                            Text(mood.rawValue)
                                .font(.caption)
                        }
                        .frame(width: 74, height: 68)
                        .foregroundStyle(moodDraft == mood ? Color(meditationHex: mood.tintHex) : Color.secondary)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color(meditationHex: mood.tintHex).opacity(moodDraft == mood ? 0.18 : 0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(
                                    Color(meditationHex: mood.tintHex).opacity(moodDraft == mood ? 0.9 : 0.1),
                                    lineWidth: moodDraft == mood ? 2 : 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            TextField("备注（可选）", text: $noteDraft, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...3)

            Button(action: onSave) {
                Text(confirmTitle)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .foregroundStyle(.white)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(meditationHex: "5E9E8B"))
                    )
            }
            .buttonStyle(.plain)

            Button("稍后再说") {
                core.showingCompletion = false
                showEditSheet = false
                editingSessionID = nil
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(20)
        .presentationDetents([.medium, .large])
    }

    // MARK: - 工具

    private var tintColor: Color {
        if core.settings.selectedPresetID == "custom" {
            return Color(meditationHex: "6C8EBF")
        }
        return Color(meditationHex: core.selectedPreset?.tintHex ?? "5E9E8B")
    }

    private var guideScale: CGFloat {
        let p = CGFloat(core.breathPhaseProgress)
        switch core.breathPhase {
        case .inhale: return 0.72 + p * 0.28
        case .exhale: return 1.0 - p * 0.28
        case .hold: return 1.0
        case .rest: return 0.72
        }
    }

    private func formatTime(_ seconds: Int) -> String {
        let m = seconds / 60
        let s = seconds % 60
        return String(format: "%02d:%02d", m, s)
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
