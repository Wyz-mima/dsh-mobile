import Foundation
import SwiftUI

// MARK: - 数据模型

/// 一张画廊卡片。内容用 emoji + 渐变 + 文字占位，不依赖任何图片资源。
struct GalleryCard: Identifiable, Codable, Hashable {
    let id: UUID
    let emoji: String
    let title: String
    let subtitle: String
    let themeIndex: Int

    init(id: UUID = UUID(),
         emoji: String,
         title: String,
         subtitle: String,
         themeIndex: Int) {
        self.id = id
        self.emoji = emoji
        self.title = title
        self.subtitle = subtitle
        self.themeIndex = themeIndex
    }
}

/// 一次滑动的记录，用于“恢复/撤销”操作。
struct SwipeHistory: Codable, Hashable {
    let card: GalleryCard
    let liked: Bool
}

/// 落盘到 UserDefaults 的整体状态。
private struct GalleryState: Codable {
    var cards: [GalleryCard]
    var liked: [GalleryCard]
    var history: [SwipeHistory]
    var viewedCount: Int
    var themeIndex: Int
}

/// 一套渐变主题。Color 不适合直接归档，只把主题下标存进 UserDefaults。
struct ThemePreset: Identifiable {
    let id: Int
    let name: String
    let topColor: Color
    let bottomColor: Color
    let accent: Color
}

// MARK: - 核心逻辑

final class ParallaxGalleryCore: ObservableObject {

    /// 4 套预设渐变。切换主题影响全局卡片与背景。
    static let themes: [ThemePreset] = [
        ThemePreset(id: 0,
                    name: "日落橙",
                    topColor: Color(red: 1.00, green: 0.62, blue: 0.36),
                    bottomColor: Color(red: 0.94, green: 0.29, blue: 0.45),
                    accent: .orange),
        ThemePreset(id: 1,
                    name: "深海蓝",
                    topColor: Color(red: 0.30, green: 0.68, blue: 0.96),
                    bottomColor: Color(red: 0.16, green: 0.36, blue: 0.78),
                    accent: .blue),
        ThemePreset(id: 2,
                    name: "森林绿",
                    topColor: Color(red: 0.48, green: 0.85, blue: 0.58),
                    bottomColor: Color(red: 0.10, green: 0.48, blue: 0.42),
                    accent: .green),
        ThemePreset(id: 3,
                    name: "暮光紫",
                    topColor: Color(red: 0.78, green: 0.58, blue: 0.98),
                    bottomColor: Color(red: 0.36, green: 0.29, blue: 0.72),
                    accent: .purple)
    ]

    @Published var cards: [GalleryCard] = []
    @Published var liked: [GalleryCard] = []
    @Published var viewedCount: Int = 0
    @Published var themeIndex: Int = 0

    private var history: [SwipeHistory] = []
    private let storageKey = "parallax_gallery_state_v1"
    private let defaults = UserDefaults.standard

    init() {
        loadState()
    }

    // MARK: 主题与渐变

    var currentTheme: ThemePreset {
        Self.themes[themeIndex % Self.themes.count]
    }

    /// 渐变跟随全局主题，并按卡片序号交替方向，制造层次差异。
    func gradient(for card: GalleryCard) -> LinearGradient {
        let theme = currentTheme
        let colors = card.themeIndex % 2 == 0
            ? [theme.topColor, theme.bottomColor]
            : [theme.bottomColor, theme.topColor]
        return LinearGradient(colors: colors,
                              startPoint: .topLeading,
                              endPoint: .bottomTrailing)
    }

    func selectTheme(_ index: Int) {
        themeIndex = index % Self.themes.count
        saveState()
    }

    // MARK: 滑动操作

    /// 右滑：把顶部卡片抽出，进入“已喜欢”堆。
    func likeTopCard() {
        swipe(topLiked: true)
    }

    /// 左滑：跳过，只计入已浏览。
    func passTopCard() {
        swipe(topLiked: false)
    }

    private func swipe(topLiked: Bool) {
        guard !cards.isEmpty else { return }
        let card = cards.removeFirst()
        if topLiked {
            liked.append(card)
        }
        history.append(SwipeHistory(card: card, liked: topLiked))
        viewedCount += 1
        saveState()
    }

    /// 反向操作：把上一次抽出的卡片放回牌堆顶部。
    func undoLast() {
        guard let last = history.popLast() else { return }
        cards.insert(last.card, at: 0)
        if last.liked {
            liked.removeAll { $0.id == last.card.id }
        }
        viewedCount = max(0, viewedCount - 1)
        saveState()
    }

    /// 重置牌堆、已喜欢堆与统计。
    func resetCards() {
        cards = Self.defaultCards()
        liked = []
        history = []
        viewedCount = 0
        saveState()
    }

    // MARK: 默认数据

    static func defaultCards() -> [GalleryCard] {
        let seeds: [(String, String, String)] = [
            ("🌅", "晨曦海岸", "第一缕光落在海面"),
            ("🏔️", "雪峰之巅", "云海之上的寂静"),
            ("🌸", "樱花纷飞", "春日午后的粉色风暴"),
            ("🌌", "星河漫游", "银河深处的浪漫"),
            ("🍁", "秋日枫林", "层林尽染的山谷"),
            ("🐳", "深海鲸歌", "蓝色星球的低语"),
            ("🌵", "荒漠日落", "沙丘上的金色余晖"),
            ("🏯", "古城夜色", "灯火阑珊的街巷")
        ]
        var result: [GalleryCard] = []
        for (index, seed) in seeds.enumerated() {
            result.append(GalleryCard(emoji: seed.0,
                                      title: seed.1,
                                      subtitle: seed.2,
                                      themeIndex: index % themes.count))
        }
        return result
    }

    // MARK: 持久化：UserDefaults + Codable

    private func saveState() {
        let state = GalleryState(cards: cards,
                                 liked: liked,
                                 history: history,
                                 viewedCount: viewedCount,
                                 themeIndex: themeIndex)
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: storageKey)
    }

    private func loadState() {
        guard let data = defaults.data(forKey: storageKey),
              let state = try? JSONDecoder().decode(GalleryState.self, from: data) else {
            resetCards()
            return
        }
        cards = state.cards
        liked = state.liked
        history = state.history
        viewedCount = state.viewedCount
        themeIndex = state.themeIndex % Self.themes.count
    }
}
