import Foundation
import SwiftUI

struct SleepRhythmLabView: View {
    @StateObject private var core = SleepRhythmLabCore()
    @State private var showAddSheet = false
    @State private var bedtime = Date().addingTimeInterval(-8 * 3600)
    @State private var wakeTime = Date()
    @State private var quality = 4
    @State private var note = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    overviewSection
                    chartSection
                    targetSection
                    adviceSection
                    recordsSection
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("睡眠节奏实验室")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        bedtime = Date().addingTimeInterval(-8 * 3600)
                        wakeTime = Date()
                        quality = 4
                        note = ""
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .accessibilityLabel("记录睡眠")
                }
            }
            .sheet(isPresented: $showAddSheet) { addSleepSheet }
        }
    }

    // MARK: 概览卡片
    private var overviewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("睡眠概览").font(.headline)
            HStack(spacing: 12) {
                statCard(title: "近7日平均",
                         value: String(format: "%.1f h", core.weeklyAverageHours),
                         icon: "clock.badge.checkmark", color: .indigo)
                statCard(title: "连续记录",
                         value: "\(core.streakDays) 天",
                         icon: "flame.fill", color: .orange)
                statCard(title: "目标时长",
                         value: String(format: "%.1f h", core.targetHours),
                         icon: "target", color: .green)
            }
        }
    }

    @ViewBuilder
    private func statCard(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title3).foregroundStyle(color)
            Text(value).font(.headline.monospacedDigit())
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: 睡眠时长柱状图（纯 SwiftUI，无 Canvas 文字绘制）
    private var chartSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("近 7 次睡眠时长", systemImage: "chart.bar.fill").font(.headline)
            let items = core.recentRecords(limit: 7)
            if items.isEmpty {
                Text("暂无记录，点击右上角 + 添加。").font(.caption).foregroundStyle(.secondary)
            } else {
                chartBars(items)
                Text("柱高按实际时长绘制，目标 \(String(format: "%.1f", core.targetHours)) 小时")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func chartBars(_ items: [SleepRhythmLabRecord]) -> some View {
        let maxHours = max(core.targetHours + 1, items.map { $0.durationHours }.max() ?? 0)
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(items) { record in
                bar(for: record, maxHours: maxHours)
            }
        }
        .frame(height: 150)
    }

    @ViewBuilder
    private func bar(for record: SleepRhythmLabRecord, maxHours: Double) -> some View {
        let ratio = min(1, record.durationHours / maxHours)
        VStack(spacing: 4) {
            Text(String(format: "%.1f", record.durationHours))
                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            RoundedRectangle(cornerRadius: 6)
                .fill(LinearGradient(colors: [.indigo, .purple], startPoint: .bottom, endPoint: .top))
                .frame(maxWidth: .infinity)
                .frame(height: max(6, CGFloat(ratio) * 108))
            Text(shortDate(record.createdAt))
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "M/d"
        return formatter.string(from: date)
    }

    // MARK: 目标滑块
    private var targetSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("睡眠目标", systemImage: "target").font(.headline)
            HStack {
                Text("4 h").font(.caption2).foregroundStyle(.secondary)
                Slider(value: Binding(get: { core.targetHours }, set: { core.updateTarget($0) }),
                       in: 4...12, step: 0.5)
                Text("12 h").font(.caption2).foregroundStyle(.secondary)
            }
            Text(String(format: "当前目标：%.1f 小时，AI 建议会参考该目标。", core.targetHours))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 个性化建议
    private var adviceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("个性化睡眠建议", systemImage: "sparkles").font(.headline)
                Spacer()
                Button {
                    Task { await core.requestAdvice() }
                } label: {
                    if core.isRequestingAdvice {
                        ProgressView()
                    } else {
                        Label("AI 生成", systemImage: "wand.and.stars")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(core.isRequestingAdvice)
            }
            if let error = core.adviceError {
                Label(error, systemImage: "info.circle").font(.caption2).foregroundStyle(.orange)
            }
            Text(core.advice.isEmpty ? "点击「AI 生成」，根据你的睡眠记录与画像获取个性化建议。" : core.advice)
                .font(.body)
                .foregroundStyle(core.advice.isEmpty ? Color.secondary : Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color(.tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 记录列表
    private var recordsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("睡眠记录", systemImage: "list.bullet").font(.headline)
            let items = core.recentRecords(limit: 20)
            if items.isEmpty {
                Text("暂无记录，点击右上角 + 添加。").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(items) { record in recordRow(record) }
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func recordRow(_ record: SleepRhythmLabRecord) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(shortDate(record.createdAt)).font(.subheadline.weight(.semibold))
                    Text(String(format: "· %.1f h", record.durationHours))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Text(record.note.isEmpty ? record.qualityLabel : record.note)
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { star in
                    Image(systemName: star <= record.quality ? "star.fill" : "star")
                        .font(.caption2)
                        .foregroundStyle(star <= record.quality ? Color.orange : Color.secondary.opacity(0.4))
                }
            }
            Button(role: .destructive) { core.deleteRecord(id: record.id) } label: {
                Image(systemName: "trash").font(.caption)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
    }

    // MARK: 新增记录面板
    private var addSleepSheet: some View {
        NavigationStack {
            Form {
                Section("时间") {
                    DatePicker("上床时间", selection: $bedtime, displayedComponents: [.date, .hourAndMinute])
                    DatePicker("起床时间", selection: $wakeTime, displayedComponents: [.date, .hourAndMinute])
                }
                Section("质量") {
                    Stepper(value: $quality, in: 1...5) {
                        HStack {
                            Text("评分：\(quality) / 5")
                            Spacer()
                            Text(SleepRhythmLabQuality.label(quality)).foregroundStyle(.orange)
                        }
                    }
                }
                Section("备注") {
                    TextField("例如：睡前喝了热牛奶", text: $note)
                }
                Section {
                    Button("保存记录") {
                        core.addRecord(bedtime: bedtime, wakeTime: wakeTime, quality: quality, note: note)
                        showAddSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .navigationTitle("记录睡眠")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") { showAddSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
