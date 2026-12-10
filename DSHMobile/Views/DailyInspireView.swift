import Foundation
import SwiftUI

// MARK: - 颜色辅助（带模块前缀，避免与工程其它 hex 扩展冲突）

private extension Color {
    init(dailyInspireHex: String) {
        let sanitized = dailyInspireHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: sanitized).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue)
    }
}

// MARK: - 主界面

/// 每日灵感卡：每日一签 + 语录分类库 + 心情匹配 + 收藏分享 + AI 定制。
/// 无需传参即可构造：DailyInspireView()
struct DailyInspireView: View {
    @StateObject private var core = DailyInspireCore.shared
    @State private var searchText: String = ""

    var body: some View {
        NavigationStack {
            List {
                statsSection
                todayCardSection
                moodSection
                librarySection
                aiSection
                favoritesSection
                historySection
            }
            .navigationTitle("每日灵感卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        withAnimation {
                            core.showDailyQuote()
                        }
                    } label: {
                        Label("今日签", systemImage: "calendar.badge.clock")
                    }
                }
            }
        }
    }

    // MARK: - 概览

    private var statsSection: some View {
        Section {
            HStack(spacing: 12) {
                DailyInspireStatBadge(title: "语录库", value: "\(core.libraryCount)", symbol: "books.vertical")
                DailyInspireStatBadge(title: "收藏", value: "\(core.favoriteCount)", symbol: "bookmark.fill")
                DailyInspireStatBadge(title: "抽取", value: "\(core.historyCount)", symbol: "shuffle")
            }
            .padding(.vertical, 4)
        } header: {
            Text("今日概览")
        }
    }

    // MARK: - 今日灵感卡

    private var todayCardSection: some View {
        Section {
            DailyInspireQuoteCard(quote: core.currentQuote, source: currentSource)

            HStack(spacing: 10) {
                Button {
                    withAnimation {
                        core.drawRandom()
                    }
                } label: {
                    Label("换一张", systemImage: "shuffle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    withAnimation {
                        core.showDailyQuote()
                    }
                } label: {
                    Label("每日一签", systemImage: "calendar")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            HStack(spacing: 10) {
                Button {
                    withAnimation {
                        _ = core.toggleFavorite(core.currentQuote)
                    }
                } label: {
                    Label(core.isFavorite(core.currentQuote) ? "已收藏" : "收藏",
                          systemImage: core.isFavorite(core.currentQuote) ? "bookmark.fill" : "bookmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                ShareLink(item: core.currentShareText) {
                    Label("分享", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            if !core.statusMessage.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                    Text(core.statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            HStack {
                Text("今日灵感卡")
                Spacer()
                Text(DailyInspireCore.dateKey(for: Date()))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 当前卡片对应的来源，从最近一条历史推断。
    private var currentSource: DailyInspireSource {
        return core.history.first?.source ?? .daily
    }

    // MARK: - 心情匹配

    private var moodSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(DailyInspireMood.allCases) { mood in
                        DailyInspireMoodChip(mood: mood, isSelected: core.currentMood == mood) {
                            withAnimation {
                                core.selectMood(mood)
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            HStack(spacing: 8) {
                Image(systemName: core.currentMood.symbolName)
                    .foregroundStyle(Color(dailyInspireHex: "7C8CFF"))
                Text(core.currentMood.advice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            ForEach(core.moodRecommendations) { quote in
                Button {
                    withAnimation {
                        core.applyMoodRecommendation(quote)
                    }
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.caption)
                            .foregroundStyle(Color(dailyInspireHex: "C07BFF"))
                            .padding(.top, 3)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(quote.text)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("— \(quote.author) · \(quote.category.rawValue)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if core.isFavorite(quote) {
                            Image(systemName: "bookmark.fill")
                                .font(.caption)
                                .foregroundStyle(Color(dailyInspireHex: "FF8A5B"))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("心情匹配推荐")
        } footer: {
            Text("根据当前心情，从励志/哲思/创作/生活库中推荐；同一天同一心情的结果稳定。")
        }
    }

    // MARK: - 语录分类库

    private var librarySection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    DailyInspireCategoryChip(label: DailyInspireConfig.allCategoryLabel,
                                             symbol: "square.grid.2x2.fill",
                                             hex: "8E8E93",
                                             isSelected: core.selectedCategory == nil) {
                        withAnimation {
                            core.selectCategory(nil)
                        }
                    }
                    ForEach(DailyInspireCategory.allCases) { category in
                        DailyInspireCategoryChip(label: category.rawValue,
                                                 symbol: category.symbolName,
                                                 hex: category.accentHex,
                                                 isSelected: core.selectedCategory == category) {
                            withAnimation {
                                core.selectCategory(category)
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索语录、作者或标签", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            let quotes = libraryQuotes()
            if quotes.isEmpty {
                HStack {
                    Spacer()
                    Text("没有匹配的语录")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                ForEach(quotes) { quote in
                    HStack(alignment: .top, spacing: 10) {
                        Button {
                            withAnimation {
                                core.applyLibraryQuote(quote)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(quote.text)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("— \(quote.author) · \(quote.metaLine)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 4)

                        Button {
                            withAnimation {
                                _ = core.toggleFavorite(quote)
                            }
                        } label: {
                            Image(systemName: core.isFavorite(quote) ? "bookmark.fill" : "bookmark")
                                .font(.caption)
                                .foregroundStyle(core.isFavorite(quote) ? Color(dailyInspireHex: "FF8A5B") : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        } header: {
            HStack {
                Text("语录分类库")
                Spacer()
                Text("\(core.categoryQuoteCount) 条")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 按当前分类与搜索词过滤语录。
    private func libraryQuotes() -> [DailyInspireQuote] {
        let base = DailyInspireLibrary.quotes(in: core.selectedCategory)
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return base }
        return base.filter { quote in
            quote.text.localizedCaseInsensitiveContains(keyword)
                || quote.author.localizedCaseInsensitiveContains(keyword)
                || quote.tag.localizedCaseInsensitiveContains(keyword)
        }
    }

    // MARK: - AI 定制

    private var aiSection: some View {
        Section {
            Toggle(isOn: $core.aiEnabled) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(Color(dailyInspireHex: "C07BFF"))
                    Text("启用 AI 定制灵感")
                }
            }

            TextField("想聊的主题，例如：坚持 / 周末 / 旅行（可留空）", text: $core.customPrompt)
                .textFieldStyle(.roundedBorder)

            Button {
                Task {
                    await core.generateCustomInspiration()
                }
            } label: {
                HStack {
                    Spacer()
                    if core.isGenerating {
                        ProgressView()
                            .padding(.trailing, 6)
                    }
                    Label(core.isGenerating ? "生成中…" : "生成定制灵感", systemImage: "wand.and.stars")
                    Spacer()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(core.isGenerating)

            Text("联网失败时自动降级为本地语录，不会中断使用。接口为匿名免费接口，请避免输入隐私信息。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } header: {
            Text("AI 定制灵感")
        }
    }

    // MARK: - 收藏夹

    private var favoritesSection: some View {
        Section {
            if core.favorites.isEmpty {
                HStack {
                    Spacer()
                    Text("还没有收藏，点卡片下方的收藏按钮试试")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                ForEach(core.favorites) { quote in
                    HStack(alignment: .top, spacing: 10) {
                        Button {
                            withAnimation {
                                core.applyLibraryQuote(quote)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(quote.text)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("— \(quote.author) · \(quote.category.rawValue)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 4)

                        ShareLink(item: "「\(quote.text)」— \(quote.author)") {
                            Image(systemName: "square.and.arrow.up")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)

                        Button(role: .destructive) {
                            withAnimation {
                                core.removeFavorite(id: quote.id)
                            }
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .onDelete { indexSet in
                    if let index = indexSet.first, index < core.favorites.count {
                        let id = core.favorites[index].id
                        withAnimation {
                            core.removeFavorite(id: id)
                        }
                    }
                }
            }
        } header: {
            HStack {
                Text("收藏夹")
                Spacer()
                Text("\(core.favoriteCount) 条")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 抽取历史

    private var historySection: some View {
        Section {
            if core.history.isEmpty {
                HStack {
                    Spacer()
                    Text("还没有抽取记录")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                ForEach(Array(core.history.prefix(8))) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: entry.source.symbolName)
                            .font(.caption)
                            .foregroundStyle(Color(dailyInspireHex: entry.quote.category.accentHex))
                            .padding(.top, 3)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.quote.text)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 6) {
                                Text(entry.source.label)
                                Text("·")
                                Text(entry.timeText)
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            withAnimation {
                                core.applyLibraryQuote(entry.quote)
                            }
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button(role: .destructive) {
                    withAnimation {
                        core.clearHistory()
                    }
                } label: {
                    HStack {
                        Spacer()
                        Label("清空历史", systemImage: "trash")
                        Spacer()
                    }
                }
            }
        } header: {
            HStack {
                Text("抽取历史")
                Spacer()
                Text("最近 8 条")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - 子视图

/// 灵感卡主体，背景渐变随分类变化。
private struct DailyInspireQuoteCard: View {
    let quote: DailyInspireQuote
    let source: DailyInspireSource

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(quote.category.rawValue, systemImage: quote.category.symbolName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(dailyInspireHex: quote.category.accentHex))
                Spacer()
                Label(source.label, systemImage: source.symbolName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Text("“\(quote.text)”")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("— \(quote.author)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(quote.tag)
                    .font(.caption2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(dailyInspireHex: quote.category.accentHex).opacity(0.18))
                    .clipShape(Capsule())
            }
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [
                    Color(dailyInspireHex: quote.category.accentHex).opacity(0.28),
                    Color(dailyInspireHex: quote.category.accentHex).opacity(0.06)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(Color(dailyInspireHex: quote.category.accentHex).opacity(0.35), lineWidth: 1)
        )
    }
}

/// 心情选择芯片。
private struct DailyInspireMoodChip: View {
    let mood: DailyInspireMood
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: mood.symbolName)
                Text(mood.rawValue)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isSelected ? Color(dailyInspireHex: "7C8CFF") : Color.secondary.opacity(0.12))
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// 分类选择芯片。
private struct DailyInspireCategoryChip: View {
    let label: String
    let symbol: String
    let hex: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(label)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isSelected ? Color(dailyInspireHex: hex) : Color.secondary.opacity(0.12))
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// 概览数据徽标。
private struct DailyInspireStatBadge: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(Color(dailyInspireHex: "7C8CFF"))
            Text(value)
                .font(.headline)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
