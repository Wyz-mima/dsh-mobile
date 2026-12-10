import SwiftUI

// MARK: - 色卡单元格
private struct PaletteCell: Identifiable {
    let id: UUID
    let mood: MoodKind
    let intensity: Int
}

// MARK: - 主视图（无参构造）
struct MoodPaletteView: View {
    @StateObject private var core = MoodPaletteCore()
    @State private var selectedMood: MoodKind = .happy
    @State private var intensity: Int = 3
    @State private var note: String = ""
    @State private var showSaved: Bool = false
    @State private var paletteScope: Int = 0   // 0 今天 / 1 本周
    @State private var adviceText: String = ""
    @State private var adviceIsAI: Bool = false
    @State private var aiFailed: Bool = false
    @State private var isLoadingAdvice: Bool = false
    @State private var showClearConfirm: Bool = false
    private let moods: [MoodKind] = MoodKind.allCases
    private let columns = [GridItem(.adaptive(minimum: 72), spacing: 12)]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    recordCard
                    paletteCard
                    trendCard
                    distributionCard
                    adviceCard
                    recentRecordsCard
                }
                .padding(16)
            }
            .background(
                LinearGradient(
                    colors: [Color(red: 0.97, green: 0.96, blue: 0.99),
                             Color(red: 0.93, green: 0.96, blue: 0.98)],
                    startPoint: .top, endPoint: .bottom
                )
                .ignoresSafeArea()
            )
            .navigationTitle("情绪调色盘")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空") { showClearConfirm = true }
                        .foregroundColor(.secondary)
                }
            }
            .alert("清空所有记录？", isPresented: $showClearConfirm) {
                Button("清空", role: .destructive) {
                    core.clearAll()
                    refreshAdvice()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("此操作不可恢复，请谨慎选择。")
            }
            .onAppear { refreshAdvice() }
        }
    }

    // MARK: 记录卡片
    private var recordCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("此刻的心情")
                .font(.headline)
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(moods) { mood in
                    Button {
                        withAnimation(Animation.spring) { selectedMood = mood }
                    } label: {
                        VStack(spacing: 6) {
                            Text(mood.emoji).font(.title2)
                            Text(mood.name)
                                .font(.caption)
                                .foregroundColor(selectedMood == mood ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 68)
                        .background(
                            RoundedRectangle(cornerRadius: 14)
                                .fill(mood.color.opacity(selectedMood == mood ? 0.55 : 0.16))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(selectedMood == mood ? mood.color : Color.clear, lineWidth: 2)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("强度：\(intensity) / 5").font(.subheadline).foregroundColor(.secondary)
                HStack(spacing: 10) {
                    ForEach(1...5, id: \.self) { level in
                        Button {
                            withAnimation(Animation.spring) { intensity = level }
                        } label: {
                            Circle()
                                .fill(level <= intensity ? selectedMood.color : Color.gray.opacity(0.2))
                                .frame(width: 26, height: 26)
                                .overlay(
                                    Text("\(level)")
                                        .font(.caption2)
                                        .foregroundColor(level <= intensity ? .white : .secondary)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            TextField("写下此刻的想法（可选）", text: $note)
                .textFieldStyle(.roundedBorder)
            Button {
                core.addRecord(mood: selectedMood, note: note, intensity: intensity)
                note = ""
                refreshAdvice()
                withAnimation(Animation.spring) { showSaved = true }
            } label: {
                Text("记录心情").font(.headline).frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(selectedMood.color)
            .overlay {
                if showSaved {
                    Text("已记下 ✓").font(.caption).foregroundColor(.secondary)
                        .offset(y: 44).transition(.opacity)
                }
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    // MARK: 情绪调色盘色卡
    private var paletteCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("情绪调色盘").font(.headline)
                Spacer()
                Picker("", selection: $paletteScope) {
                    Text("今天").tag(0)
                    Text("本周").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)
            }
            let cards = paletteItems
            if cards.isEmpty {
                Text("还没有记录，先记下第一份心情吧。")
                    .font(.subheadline).foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(cards) { item in
                        RoundedRectangle(cornerRadius: 14)
                            .fill(item.mood.color.opacity(Double(item.intensity) / 5.0))
                            .frame(height: 64)
                            .overlay(
                                VStack(spacing: 2) {
                                    Text(item.mood.emoji).font(.title3)
                                    Text("\(item.intensity)").font(.caption2).foregroundColor(.white)
                                }
                            )
                            .accessibilityLabel("\(item.mood.name)，强度 \(item.intensity)")
                    }
                }
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    // MARK: 近 7 日趋势折线（用 Path 自绘，不用 Canvas 文字）
    private var trendCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("近 7 日趋势").font(.headline)
            let points = core.dailyIntensityLast7Days()
            TrendLineChart(points: points)
                .frame(height: 150)
            HStack {
                ForEach(points) { point in
                    Text(weekdaySymbol(point.date))
                        .font(.caption2).foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            Text("纵轴为当日平均强度（0-5）")
                .font(.caption2).foregroundColor(.secondary)
        }
        .padding(16)
        .background(cardBackground)
    }

    // MARK: 情绪占比
    private var distributionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("情绪占比（本周）").font(.headline)
            let items = core.moodDistribution()
            if items.isEmpty {
                Text("暂无数据").font(.subheadline).foregroundColor(.secondary)
            } else {
                ForEach(items) { item in
                    HStack(spacing: 10) {
                        Text(item.mood.emoji)
                        Text(item.mood.name).font(.subheadline).frame(width: 36, alignment: .leading)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.gray.opacity(0.15))
                                Capsule()
                                    .fill(item.mood.color)
                                    .frame(width: geo.size.width * CGFloat(item.ratio))
                            }
                        }
                        .frame(height: 10)
                        Text("\(Int(item.ratio * 100))%")
                            .font(.caption).foregroundColor(.secondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }
            Divider()
            HStack(spacing: 6) {
                Text("🔥").font(.title3)
                Text("连续记录 \(core.streakDays()) 天")
                    .font(.subheadline).foregroundColor(.secondary)
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    // MARK: 情绪建议
    private var adviceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("给自己一句话").font(.headline)
                Spacer()
                if adviceIsAI {
                    Text("AI").font(.caption2).foregroundColor(.purple)
                }
            }
            Text(adviceText.isEmpty ? core.localAdvice(for: core.dominantMood()) : adviceText)
                .font(.body).foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
            if aiFailed {
                Text("AI 失败，已用本地结果").font(.caption2).foregroundColor(.orange)
            }
            Button {
                Task {
                    isLoadingAdvice = true
                    aiFailed = false
                    let mood = core.dominantMood() ?? .happy
                    if let text = await core.fetchRemoteAdvice(for: mood) {
                        adviceText = text
                        adviceIsAI = true
                    } else {
                        adviceText = core.localAdvice(for: core.dominantMood())
                        adviceIsAI = false
                        aiFailed = true
                    }
                    isLoadingAdvice = false
                }
            } label: {
                HStack(spacing: 6) {
                    if isLoadingAdvice { ProgressView().scaleEffect(0.8) }
                    Text(isLoadingAdvice ? "生成中…" : "换一句温柔建议")
                }
                .font(.subheadline)
            }
            .disabled(isLoadingAdvice)
            .buttonStyle(.bordered)
            .tint(.purple)
        }
        .padding(16)
        .background(cardBackground)
    }

    // MARK: 最近记录（可删除）
    private var recentRecordsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("最近记录").font(.headline)
            let items = Array(core.records.prefix(20))
            if items.isEmpty {
                Text("暂无记录").font(.subheadline).foregroundColor(.secondary)
            } else {
                ForEach(items) { record in
                    HStack(spacing: 10) {
                        Text(record.mood.emoji).font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(record.mood.name).font(.subheadline)
                                Text("强度 \(record.intensity)").font(.caption2).foregroundColor(.secondary)
                            }
                            if !record.note.isEmpty {
                                Text(record.note).font(.caption).foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        Button {
                            core.deleteRecord(record)
                            refreshAdvice()
                        } label: {
                            Image(systemName: "trash").foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    // MARK: 辅助
    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(Color.white.opacity(0.85))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(Color.gray.opacity(0.12), lineWidth: 1)
            )
    }
    private var paletteItems: [PaletteCell] {
        let source = paletteScope == 0 ? core.todayRecords() : core.weekRecords()
        return Array(source.prefix(48)).map {
            PaletteCell(id: $0.id, mood: $0.mood, intensity: $0.intensity)
        }
    }
    private func refreshAdvice() {
        adviceText = core.localAdvice(for: core.dominantMood())
        adviceIsAI = false
        aiFailed = false
    }
    private func weekdaySymbol(_ date: Date) -> String {
        let symbols = ["日", "一", "二", "三", "四", "五", "六"]
        let weekday = Calendar.current.component(.weekday, from: date)
        return symbols[weekday - 1]
    }
}

// MARK: - 自绘趋势折线（Path）
private struct TrendLineChart: View {
    let points: [MoodDayPoint]
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let coords: [CGPoint] = buildPoints(width: width, height: height)
            ZStack {
                // 面积渐变
                Path { path in
                    guard coords.count > 1, let first = coords.first, let last = coords.last else { return }
                    path.move(to: CGPoint(x: first.x, y: height))
                    for point in coords { path.addLine(to: point) }
                    path.addLine(to: CGPoint(x: last.x, y: height))
                    path.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [Color.purple.opacity(0.28), Color.purple.opacity(0.02)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                // 折线
                Path { path in
                    guard let first = coords.first else { return }
                    path.move(to: first)
                    for point in coords.dropFirst() { path.addLine(to: point) }
                }
                .stroke(Color.purple, lineWidth: 2.5)
                // 数据点
                ForEach(Array(coords.indices), id: \.self) { index in
                    Circle()
                        .fill(Color.white)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color.purple, lineWidth: 2))
                        .position(coords[index])
                }
            }
        }
    }
    private func buildPoints(width: CGFloat, height: CGFloat) -> [CGPoint] {
        guard points.count > 1 else { return [] }
        let stepX = width / CGFloat(points.count - 1)
        return points.enumerated().map { index, point in
            CGPoint(x: CGFloat(index) * stepX,
                    y: height - (CGFloat(point.value) / 5.0) * height)
        }
    }
}