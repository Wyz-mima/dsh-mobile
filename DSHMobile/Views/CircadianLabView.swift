import SwiftUI

/// 昼夜节律生物钟优化器：热力条 + 打卡 + 睡眠点 + 时间窗建议（全程可降级）
struct CircadianLabView: View {
    @StateObject private var core = CircadianLabCore()
    @State private var bedDraft: Double = 23
    @State private var wakeDraft: Double = 7
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    overviewSection
                    heatmapSection
                    checkInSection
                    sleepSection
                    windowsSection
                    adviceSection
                    recordsSection
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("昼夜节律实验室")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") { core.clearAll() }
                }
            }
            .onAppear {
                bedDraft = core.bedTime
                wakeDraft = core.wakeTime
            }
        }
    }
    // MARK: 顶部概览
    private var overviewSection: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [.indigo, .purple],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "clock.badge.checkmark")
                    .font(.title2)
                    .foregroundStyle(.white)
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 6) {
                Text("你的精力峰值 · \(CircadianLabCore.hourText(core.peakHour))")
                    .font(.headline)
                Text(core.statusMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 5) {
                    Image(systemName: core.adviceSource == .ai ? "sparkles" : "wrench.and.screwdriver")
                    Text(core.adviceSource.rawValue)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(core.adviceSource == .ai ? .blue : .orange)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background((core.adviceSource == .ai ? Color.blue : Color.orange).opacity(0.14),
                            in: Capsule())
            }
            Spacer(minLength: 0)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
    // MARK: 24 小时精力热力条（SwiftUI 图形 + Text 标签，不在 Canvas 画字）
    private var heatmapSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("24 小时精力分布", systemImage: "chart.bar.fill")
                    .font(.headline)
                Spacer()
                Text("点按柱条可选中时段")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<24, id: \.self) { hour in
                    let value = core.hourlyEnergy[hour]
                    RoundedRectangle(cornerRadius: 2)
                        .fill(barColor(value).gradient)
                        .frame(maxWidth: .infinity)
                        .frame(height: 14 + CGFloat(value) * 86)
                        .overlay(
                            RoundedRectangle(cornerRadius: 2)
                                .stroke(hour == Int(core.selectedHour) ? Color.primary : Color.clear,
                                        lineWidth: 2)
                        )
                        .onTapGesture { core.selectedHour = Double(hour) }
                }
            }
            .frame(height: 104)
            HStack {
                ForEach([0, 6, 12, 18, 23], id: \.self) { hour in
                    Text(CircadianLabCore.hourText(hour))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if hour != 23 { Spacer(minLength: 0) }
                }
            }
            HStack(spacing: 12) {
                legend(color: .blue, text: "低效")
                legend(color: .teal, text: "平稳")
                legend(color: .green, text: "良好")
                legend(color: .orange, text: "高峰")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
        }
    }
    private func barColor(_ value: Double) -> Color {
        switch value {
        case 0..<0.3: return .blue
        case 0.3..<0.55: return .teal
        case 0.55..<0.78: return .green
        default: return .orange
        }
    }
    // MARK: 精力打卡
    private var checkInSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("精力打卡", systemImage: "plus.circle.fill")
                .font(.headline)
            VStack(spacing: 4) {
                HStack {
                    Text("时段")
                    Spacer()
                    Text(CircadianLabCore.hourText(Int(core.selectedHour)))
                        .fontWeight(.semibold).foregroundStyle(.blue)
                }
                Slider(value: $core.selectedHour, in: 0...23, step: 1).tint(.blue)
            }
            VStack(spacing: 4) {
                HStack {
                    Text("精力等级")
                    Spacer()
                    Text("\(Int(core.selectedEnergy)) / 5")
                        .fontWeight(.semibold).foregroundStyle(.orange)
                }
                Slider(value: $core.selectedEnergy, in: 1...5, step: 1).tint(.orange)
            }
            Button {
                core.addEntry()
            } label: {
                Text("记录此刻精力")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(.blue)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
    // MARK: 睡眠点设置
    private var sleepSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("睡眠点", systemImage: "moon.zzz.fill")
                .font(.headline)
            VStack(spacing: 4) {
                HStack {
                    Text("入睡时间")
                    Spacer()
                    Text(CircadianLabCore.hourText(Int(bedDraft)))
                        .fontWeight(.semibold).foregroundStyle(.purple)
                }
                Slider(value: $bedDraft, in: 20...26, step: 0.5).tint(.purple)
            }
            VStack(spacing: 4) {
                HStack {
                    Text("起床时间")
                    Spacer()
                    Text(CircadianLabCore.hourText(Int(wakeDraft) % 24))
                        .fontWeight(.semibold).foregroundStyle(.indigo)
                }
                Slider(value: $wakeDraft, in: 4...12, step: 0.5).tint(.indigo)
            }
            Button {
                core.updateSleep(bed: bedDraft.truncatingRemainder(dividingBy: 24), wake: wakeDraft)
            } label: {
                Text("保存睡眠点并重算曲线")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(LinearGradient(colors: [.purple, .indigo],
                                               startPoint: .leading, endPoint: .trailing),
                                in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(.white)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
    // MARK: 时间窗建议
    private var windowsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("最佳时间窗", systemImage: "calendar.badge.clock")
                .font(.headline)
            ForEach(core.windows) { window in
                windowCard(window)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
    private func windowCard(_ window: CircadianLabWindow) -> some View {
        HStack(spacing: 12) {
            Image(systemName: window.kind.icon)
                .font(.title3).foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(kindColor(window.kind).gradient, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(window.title).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(CircadianLabCore.hourText(Int(window.startHour)))–\(CircadianLabCore.hourText(Int(window.endHour)))")
                        .font(.caption.weight(.semibold)).foregroundStyle(kindColor(window.kind))
                }
                Text(window.reason)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
    private func kindColor(_ kind: CircadianLabWindowKind) -> Color {
        switch kind {
        case .work: return .blue
        case .rest: return .teal
        case .exercise: return .orange
        }
    }
    // MARK: AI 个性化建议
    private var adviceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("个性化作息建议", systemImage: "sparkles").font(.headline)
                Spacer()
                if core.isLoading { ProgressView() }
            }
            Text(core.adviceText)
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task { await core.requestAdvice() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "wand.and.stars")
                    Text(core.isLoading ? "生成中…" : "生成个性化建议")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(LinearGradient(colors: [.blue, .purple],
                                           startPoint: .leading, endPoint: .trailing),
                            in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(.white)
            }
            .disabled(core.isLoading)
            Text("网络不可用时自动使用本地规律生成建议")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
    // MARK: 最近记录
    private var recordsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("最近打卡", systemImage: "clock.arrow.circlepath").font(.headline)
                Spacer()
                Text("\(core.entries.count) 条").font(.caption).foregroundStyle(.secondary)
            }
            if core.entries.isEmpty {
                Text("暂无记录，点击上方按钮打卡后会自动保存在本机")
                    .font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
            } else {
                ForEach(core.entries.suffix(5).reversed()) { entry in
                    HStack {
                        Image(systemName: "bolt.fill").foregroundStyle(.orange)
                        Text(CircadianLabCore.hourText(entry.hour)).font(.subheadline)
                        Spacer()
                        Text("精力 \(Int(entry.energy)) / 5")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

#Preview {
    CircadianLabView()
}
