//
//  SessionInsightsView.swift
//  DSHMobile
//
//  会话分析面板：消息数 / 参与角色 / 时长 / 活跃度热力图 / 高频词。
//  数据直接来自 ChatViewModel.sessions（ChatSession + ChatMessage），只读，不改模型。
//  纯 SwiftUI（LazyVGrid + Path 风格色块），主题色取自 @Environment(\.appTheme)。
//

import SwiftUI

@MainActor
struct SessionInsightsView: View {
    @Environment(\.appTheme) private var theme
    let sessions: [ChatSession]

    private var allMessages: [ChatMessage] { sessions.flatMap { $0.messages } }
    private var userMessages: [ChatMessage] { allMessages.filter { $0.role == "user" } }
    private var assistantMessages: [ChatMessage] { allMessages.filter { $0.role == "assistant" } }

    private var activeDays: Int {
        Set(allMessages.map { UsageHistoryService.dayKey($0.createdAt) }).count
    }

    private var totalDuration: TimeInterval {
        sessions.reduce(0) { sum, session in
            guard let first = session.messages.map(\.createdAt).min(),
                  let last = session.messages.map(\.createdAt).max() else { return sum }
            return sum + max(0, last.timeIntervalSince(first))
        }
    }

    private var durationText: String {
        let minutes = Int(totalDuration / 60)
        if minutes < 60 { return "\(minutes) 分钟" }
        return "\(minutes / 60) 小时 \(minutes % 60) 分"
    }

    private struct HeatCell: Identifiable {
        let id = UUID()
        let key: String
        let count: Int
        let isFuture: Bool
    }

    private var heatCells: [HeatCell] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let weekday = cal.component(.weekday, from: today)     // 1 = 周日
        let back = 7 * (weekday - 1) + 7 * 7                   // 8 周，从周日对齐
        guard let start = cal.date(byAdding: .day, value: -back, to: today) else { return [] }

        let counts = Dictionary(grouping: allMessages, by: { UsageHistoryService.dayKey($0.createdAt) })
            .mapValues { $0.count }

        var cells: [HeatCell] = []
        for offset in 0..<56 {
            guard let date = cal.date(byAdding: .day, value: offset, to: start) else { continue }
            let key = UsageHistoryService.dayKey(date)
            cells.append(HeatCell(key: key, count: counts[key] ?? 0, isFuture: date > today))
        }
        return cells
    }

    private struct WordCount: Identifiable {
        let id = UUID()
        let word: String
        let count: Int
    }

    private var topWords: [WordCount] {
        var freq: [String: Int] = [:]
        for message in userMessages {
            for token in tokenize(message.content) where token.count >= 2 && token.count <= 8 {
                if token.allSatisfy(\.isNumber) { continue }
                freq[token, default: 0] += 1
            }
        }
        return freq.sorted { $0.value > $1.value }
            .prefix(10)
            .map { WordCount(word: $0.key, count: $0.value) }
    }

    private var heatMax: Int { max(heatCells.map(\.count).max() ?? 1, 1) }
    private var wordMax: Int { max(topWords.map(\.count).max() ?? 1, 1) }

    /// 轻量分词：连续字母/数字成词；长中文串拆 2-gram。不是 NLP 分词，仅作概览。
    private func tokenize(_ text: String) -> [String] {
        var raw: [String] = []
        var buffer = ""
        for ch in text {
            if ch.isLetter || ch.isNumber {
                buffer.append(ch)
            } else if !buffer.isEmpty {
                raw.append(buffer)
                buffer = ""
            }
        }
        if !buffer.isEmpty { raw.append(buffer) }

        var result: [String] = []
        for token in raw {
            if token.count > 6, token.allSatisfy({ isCJK($0) }) {
                let chars = Array(token)
                for i in 0..<(chars.count - 1) {
                    result.append(String(chars[i...i + 1]))
                }
            } else {
                result.append(token)
            }
        }
        return result
    }

    private func isCJK(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first else { return false }
        let value = scalar.value          // UInt32，避免与 Int 范围直接比较
        return value >= 0x4E00 && value <= 0x9FFF
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                    StatTile(title: "会话数", value: "\(sessions.count)", color: theme.accent)
                    StatTile(title: "消息总数", value: "\(allMessages.count)", color: theme.glowA)
                    StatTile(title: "我 / AI", value: "\(userMessages.count) / \(assistantMessages.count)", color: theme.glowB)
                    StatTile(title: "活跃天数", value: "\(activeDays)", color: theme.accent)
                    StatTile(title: "累计时长", value: durationText, color: theme.glowB)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("活跃度热力图（近 8 周）").font(.headline)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                        ForEach(heatCells) { cell in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(cell.isFuture
                                      ? Color.secondary.opacity(0.08)
                                      : theme.accent.opacity(cell.count == 0
                                          ? 0.12
                                          : 0.25 + 0.75 * min(1, Double(cell.count) / Double(heatMax))))
                                .aspectRatio(1, contentMode: .fit)
                        }
                    }
                    Text("颜色越深，当天消息越多。").font(.caption2).foregroundStyle(.secondary)
                }

                if !topWords.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("高频词 Top 10（我的提问）").font(.headline)
                        ForEach(topWords) { item in
                            HStack(spacing: 8) {
                                Text(item.word).font(.caption).frame(width: 70, alignment: .leading).lineLimit(1)
                                GeometryReader { geo in
                                    Capsule()
                                        .fill(theme.accent.opacity(0.25))
                                        .overlay(alignment: .leading) {
                                            Capsule()
                                                .fill(theme.accent)
                                                .frame(width: geo.size.width * CGFloat(item.count) / CGFloat(wordMax))
                                        }
                                }
                                .frame(height: 8)
                                Text("\(item.count)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .navigationTitle("会话分析")
    }
}

private struct StatTile: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.title3).bold().foregroundStyle(color).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}
