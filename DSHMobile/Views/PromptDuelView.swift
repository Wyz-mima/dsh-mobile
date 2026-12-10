import Foundation
import SwiftUI

private enum PromptDuelTab: Hashable { case arena, stats, history }

struct PromptDuelView: View {
    @StateObject private var core = PromptDuelCore()
    @State private var tab: PromptDuelTab = .arena
    @State private var taskText = ""
    @State private var promptA = ""
    @State private var promptB = ""
    @State private var useAI = true
    @State private var isLoading = false
    @State private var statusMessage = "填写题目与两个候选提示词，开始对战吧"
    @State private var currentResult: PromptDuelResult?
    @State private var winner: PromptDuelWinner = .none
    @State private var scoreA = PromptDuelScore()
    @State private var scoreB = PromptDuelScore()

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("", selection: $tab) {
                    Text("对战").tag(PromptDuelTab.arena)
                    Text("统计").tag(PromptDuelTab.stats)
                    Text("历史").tag(PromptDuelTab.history)
                }
                .pickerStyle(.segmented).padding(.horizontal)
                switch tab {
                case .arena: arenaPane
                case .stats: statsPane
                case .history: historyPane
                }
            }
            .navigationTitle("提示词对战")
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
        }
    }

    // MARK: 对战页
    private var arenaPane: some View {
        ScrollView {
            VStack(spacing: 16) {
                examplesSection
                inputSection
                actionSection
                if let result = currentResult { resultSection(result) }
            }.padding()
        }
    }

    private var examplesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("示例对战题目（点击一键填入）").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(PromptDuelCore.examples) { ex in
                        Button {
                            taskText = ex.task
                            promptA = ex.promptA
                            promptB = ex.promptB
                            currentResult = nil
                            statusMessage = "已填入示例：\(ex.title)"
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ex.title).font(.subheadline).fontWeight(.semibold)
                                Text(ex.task).font(.caption).foregroundColor(.secondary).lineLimit(2)
                            }
                            .padding(10).frame(width: 170, alignment: .leading)
                            .background(Color.blue.opacity(0.08)).cornerRadius(12)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("任务 / 题目").font(.subheadline).fontWeight(.semibold)
                TextField("例如：写一句产品功能介绍", text: $taskText).textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("候选提示词 A").font(.subheadline).fontWeight(.semibold)
                TextEditor(text: $promptA).frame(minHeight: 80).padding(6)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.blue.opacity(0.5)))
                    .cornerRadius(10)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("候选提示词 B").font(.subheadline).fontWeight(.semibold)
                TextEditor(text: $promptB).frame(minHeight: 80).padding(6)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.purple.opacity(0.5)))
                    .cornerRadius(10)
            }
            Toggle("使用 AI 生成（失败自动降级到本地模拟）", isOn: $useAI).font(.subheadline)
        }
        .padding(14).background(Color(.secondarySystemGroupedBackground)).cornerRadius(16)
    }

    private var actionSection: some View {
        VStack(spacing: 8) {
            Button {
                Task { await startDuel() }
            } label: {
                HStack(spacing: 8) {
                    if isLoading { ProgressView().tint(.white) }
                    Image(systemName: "bolt.fill")
                    Text(isLoading ? "生成中…" : "开始对战")
                }
                .font(.headline).foregroundColor(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(LinearGradient(colors: [.blue, .purple],
                                           startPoint: .leading, endPoint: .trailing))
                .cornerRadius(14)
            }.disabled(isLoading)
            Text(statusMessage).font(.caption)
                .foregroundColor(statusMessage.contains("失败") ? Color.orange : Color.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func resultSection(_ result: PromptDuelResult) -> some View {
        VStack(spacing: 14) {
            Text("对战结果（并排对比 · 投票 · 评分）")
                .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .top, spacing: 12) {
                PromptDuelAnswerCard(
                    title: "候选 A", answer: result.answerA, accent: .blue,
                    isWinner: winner == .a,
                    onSelect: { withAnimation(.spring(response: 0.3)) { winner = .a } },
                    score: $scoreA
                )
                PromptDuelAnswerCard(
                    title: "候选 B", answer: result.answerB, accent: .purple,
                    isWinner: winner == .b,
                    onSelect: { withAnimation(.spring(response: 0.3)) { winner = .b } },
                    score: $scoreB
                )
            }
            Button { withAnimation(.spring(response: 0.3)) { winner = .tie } } label: {
                Text(winner == .tie ? "已判定为平局 ✓" : "判定为平局")
                    .font(.subheadline).fontWeight(.semibold)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .foregroundColor(winner == .tie ? Color.white : Color.orange)
                    .background(winner == .tie ? Color.orange : Color.orange.opacity(0.12))
                    .cornerRadius(10)
            }.buttonStyle(.plain)
            Button { saveCurrent(result) } label: {
                HStack {
                    Image(systemName: "square.and.arrow.down")
                    Text("保存本场对战")
                }
                .font(.subheadline).fontWeight(.semibold).foregroundColor(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(Color.green).cornerRadius(10)
            }.buttonStyle(.plain)
        }
    }

    // MARK: 统计页
    private var statsPane: some View {
        let s = core.stats
        return ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    Text("总对战场数").font(.subheadline).foregroundColor(.white.opacity(0.85))
                    Text("\(s.total)").font(.system(size: 48, weight: .bold)).foregroundColor(.white)
                    Text("平均评分 \(formatNumber(s.overallAverage)) / 5")
                        .font(.caption).foregroundColor(.white.opacity(0.85))
                }
                .frame(maxWidth: .infinity).padding(28)
                .background(LinearGradient(colors: [.blue, .purple],
                                           startPoint: .topLeading, endPoint: .bottomTrailing))
                .cornerRadius(20)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    statCard("A 胜率", percentText(s.aWinRate), .blue)
                    statCard("B 胜率", percentText(s.bWinRate), .purple)
                    statCard("A 平均评分", formatNumber(s.averageA), .blue)
                    statCard("B 平均评分", formatNumber(s.averageB), .purple)
                    statCard("A 胜场", "\(s.aWins)", .blue)
                    statCard("B 胜场", "\(s.bWins)", .purple)
                    statCard("平局场数", "\(s.ties)", .orange)
                    statCard("评分口径", "1 - 5 星", .gray)
                }
                if s.total > 0 {
                    Button("清空全部历史", role: .destructive) { core.clearAll() }
                }
            }.padding()
        }
    }

    private func statCard(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.title2).fontWeight(.bold).foregroundColor(color)
        }
        .frame(maxWidth: .infinity).padding()
        .background(Color(.secondarySystemGroupedBackground)).cornerRadius(14)
    }

    // MARK: 历史页
    private var historyPane: some View {
        List {
            if core.records.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock").font(.largeTitle).foregroundColor(.secondary)
                    Text("还没有对战记录").foregroundColor(.secondary)
                    Text("去「对战」页完成一场吧").font(.caption).foregroundColor(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 40)
            } else {
                ForEach(core.records) { record in
                    NavigationLink { PromptDuelDetailView(record: record) } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.task).font(.subheadline).lineLimit(1)
                                Text("\(formatDate(record.date)) · 平均 \(formatNumber((record.scoreA.average + record.scoreB.average) / 2)) 分")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Text(record.winner.label).font(.caption).fontWeight(.semibold)
                                .foregroundColor(.white).padding(.horizontal, 8).padding(.vertical, 4)
                                .background(winnerColor(record.winner)).cornerRadius(8)
                        }.padding(.vertical, 4)
                    }
                }.onDelete { offsets in core.deleteRecords(at: offsets) }
            }
        }.listStyle(.insetGrouped)
    }

    // MARK: 逻辑与工具
    private func startDuel() async {
        guard !taskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !promptA.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !promptB.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            statusMessage = "请先填写题目与两个候选提示词"
            return
        }
        isLoading = true
        statusMessage = ""
        let result = await core.generate(task: taskText, promptA: promptA,
                                         promptB: promptB, useAI: useAI)
        isLoading = false
        currentResult = result
        winner = .none
        scoreA = PromptDuelScore()
        scoreB = PromptDuelScore()
        statusMessage = result.note
    }

    private func saveCurrent(_ result: PromptDuelResult) {
        let record = PromptDuelRecord(
            task: taskText, promptA: promptA, promptB: promptB,
            answerA: result.answerA, answerB: result.answerB,
            winner: winner, scoreA: scoreA, scoreB: scoreB, aiUsed: result.aiUsed
        )
        core.addRecord(record)
        currentResult = nil
        statusMessage = "本场对战已保存到历史"
        tab = .history
    }

    private func formatNumber(_ value: Double) -> String { String(format: "%.1f", value) }
    private func percentText(_ value: Double) -> String { String(format: "%.0f%%", value * 100) }
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
    private func winnerColor(_ w: PromptDuelWinner) -> Color {
        switch w {
        case .a: return .blue
        case .b: return .purple
        case .tie: return .orange
        case .none: return .gray
        }
    }
}

// MARK: 星级评分（用普通 Image，不用 Canvas）
private struct PromptDuelStars: View {
    let label: String
    @Binding var value: Int
    var body: some View {
        HStack(spacing: 4) {
            Text(label).font(.caption).foregroundColor(.secondary)
                .frame(width: 44, alignment: .leading)
            HStack(spacing: 1) {
                ForEach(1...5, id: \.self) { i in
                    Button {
                        withAnimation(.spring(response: 0.25)) { value = i }
                    } label: {
                        Image(systemName: i <= value ? "star.fill" : "star")
                            .font(.system(size: 16))
                            .foregroundColor(i <= value ? Color.orange : Color.gray.opacity(0.35))
                    }.buttonStyle(.plain)
                }
            }
            Text("\(value)").font(.caption2).foregroundColor(.secondary)
        }
    }
}

// MARK: 结果卡片
private struct PromptDuelAnswerCard: View {
    let title: String
    let answer: String
    let accent: Color
    let isWinner: Bool
    let onSelect: () -> Void
    @Binding var score: PromptDuelScore
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.subheadline).fontWeight(.bold).foregroundColor(accent)
                Spacer()
                if isWinner { Image(systemName: "crown.fill").foregroundColor(.orange) }
            }
            Text(answer).font(.footnote)
                .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
                .padding(10).background(accent.opacity(0.07)).cornerRadius(10)
            Button { onSelect() } label: {
                Text(isWinner ? "已选为胜者 ✓" : "设为胜者")
                    .font(.caption).fontWeight(.semibold).frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundColor(isWinner ? Color.white : accent)
                    .background(isWinner ? accent : accent.opacity(0.12)).cornerRadius(8)
            }.buttonStyle(.plain)
            VStack(spacing: 6) {
                PromptDuelStars(label: "相关度",
                    value: Binding(get: { score.relevance }, set: { score.relevance = $0 }))
                PromptDuelStars(label: "清晰度",
                    value: Binding(get: { score.clarity }, set: { score.clarity = $0 }))
                PromptDuelStars(label: "创意",
                    value: Binding(get: { score.creativity }, set: { score.creativity = $0 }))
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .stroke(isWinner ? accent : Color.clear, lineWidth: 2))
        .cornerRadius(14)
    }
}

// MARK: 历史详情
private struct PromptDuelDetailView: View {
    let record: PromptDuelRecord
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(record.task).font(.title3).fontWeight(.bold)
                HStack(spacing: 6) {
                    Image(systemName: "trophy").foregroundColor(.orange)
                    Text("胜者：\(record.winner.label)")
                    Text("·").foregroundColor(.secondary)
                    Text(record.aiUsed ? "AI 生成" : "本地模拟")
                    Spacer()
                    Text(formatDate(record.date)).font(.caption).foregroundColor(.secondary)
                }.font(.subheadline)
                detailBlock("候选 A 提示词", record.promptA, .blue)
                detailBlock("候选 A 回答", record.answerA, .blue)
                detailBlock("候选 B 提示词", record.promptB, .purple)
                detailBlock("候选 B 回答", record.answerB, .purple)
                VStack(alignment: .leading, spacing: 6) {
                    Text("评分明细").font(.headline)
                    scoreLine("候选 A", record.scoreA)
                    scoreLine("候选 B", record.scoreB)
                }.padding(12).background(Color(.secondarySystemGroupedBackground)).cornerRadius(14)
            }.padding()
        }
        .navigationTitle("对战详情").navigationBarTitleDisplayMode(.inline)
    }
    private func detailBlock(_ title: String, _ content: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline).fontWeight(.semibold).foregroundColor(color)
            Text(content).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                .padding(10).background(color.opacity(0.07)).cornerRadius(10)
        }
    }
    private func scoreLine(_ name: String, _ s: PromptDuelScore) -> some View {
        HStack {
            Text(name).font(.caption).frame(width: 56, alignment: .leading)
            Text("相关 \(s.relevance) · 清晰 \(s.clarity) · 创意 \(s.creativity)")
                .font(.caption).foregroundColor(.secondary)
            Spacer()
            Text(String(format: "%.1f", s.average)).font(.caption).fontWeight(.bold)
        }
    }
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
}
