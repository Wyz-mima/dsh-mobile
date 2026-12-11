import Foundation
import SwiftUI
import UIKit
import CoreGraphics

// MARK: - 翻转方向

enum FlipCardGalleryAxis: String, CaseIterable, Identifiable {
    case horizontal
    case vertical

    var id: String { rawValue }

    var label: String {
        switch self {
        case .horizontal: return "水平翻面"
        case .vertical: return "垂直翻面"
        }
    }

    /// rotation3DEffect 使用的标准坐标轴（避免调用处写错 axis 参数）
    var axis: (x: CGFloat, y: CGFloat, z: CGFloat) {
        switch self {
        case .horizontal: return (x: 0, y: 1, z: 0)
        case .vertical: return (x: 1, y: 0, z: 0)
        }
    }
}

// MARK: - 卡片模型

struct FlipCardGalleryCard: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var subtitle: String
    var frontText: String
    var backText: String
    /// 主题色以十六进制字符串持久化，避免把 Color 编码进 UserDefaults
    var hex: String
    var symbol: String
    var isFavorite: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        subtitle: String,
        frontText: String,
        backText: String,
        hex: String,
        symbol: String,
        isFavorite: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.frontText = frontText
        self.backText = backText
        self.hex = hex
        self.symbol = symbol
        self.isFavorite = isFavorite
        self.createdAt = createdAt
    }
}

// MARK: - 核心工具（颜色转换 / 示例数据）

enum FlipCardGalleryCore {
    /// 预设主题色，新增表单里直接挑选
    static let palette: [String] = [
        "#FF6B6B", "#4ECDC4", "#45B7D1", "#96CEB4",
        "#F7B731", "#D4A5A5", "#9B59B6", "#3498DB"
    ]

    /// 不用全局 extension Color.init(hex:)，改为 Core 静态函数
    static func color(hex: String) -> Color {
        var raw = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("#") { raw.removeFirst() }
        var value: UInt64 = 0
        guard Scanner(string: raw).scanHexInt64(&value) else {
            return Color(red: 0.35, green: 0.55, blue: 0.95)
        }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    /// 内置 9 张示例卡
    static let sampleCards: [FlipCardGalleryCard] = [
        FlipCardGalleryCard(title: "星海", subtitle: "Cosmos", frontText: "抬头可见的浪漫",
                            backText: "宇宙中约有上千亿个星系，每一颗尘埃都曾参与恒星的诞生。",
                            hex: "#9B59B6", symbol: "star.circle.fill", isFavorite: true),
        FlipCardGalleryCard(title: "潮汐", subtitle: "Tide", frontText: "月亮牵引的呼吸",
                            backText: "潮汐主要由月球与太阳的引力差驱动，海岸线因此永不停歇地改写。",
                            hex: "#45B7D1", symbol: "water.waves", isFavorite: false),
        FlipCardGalleryCard(title: "森林", subtitle: "Forest", frontText: "光合作用的奇迹",
                            backText: "一棵成年树每天可蒸腾数百升水，相当于为周围空气开启天然空调。",
                            hex: "#96CEB4", symbol: "leaf.fill", isFavorite: false),
        FlipCardGalleryCard(title: "火山", subtitle: "Volcano", frontText: "地球内部的脉搏",
                            backText: "地幔对流把热量送往地壳，火山喷发是地球释放压力的方式之一。",
                            hex: "#FF6B6B", symbol: "flame.fill", isFavorite: false),
        FlipCardGalleryCard(title: "沙漠", subtitle: "Desert", frontText: "风塑造的舞台",
                            backText: "沙丘会以每年数米的速度移动，风的方向写定了它们的轮廓。",
                            hex: "#F7B731", symbol: "sun.max.fill", isFavorite: false),
        FlipCardGalleryCard(title: "深海", subtitle: "Abyss", frontText: "光到不了的地方",
                            backText: "超过两百米后阳光几乎消失，深海生物用生物发光彼此交流。",
                            hex: "#3498DB", symbol: "drop.fill", isFavorite: true),
        FlipCardGalleryCard(title: "城市", subtitle: "City", frontText: "钢铁与烟火",
                            backText: "城市热岛效应让中心区比郊区高出数摄氏度，夜晚尤其明显。",
                            hex: "#D4A5A5", symbol: "building.2.fill", isFavorite: false),
        FlipCardGalleryCard(title: "音乐", subtitle: "Music", frontText: "频率的情绪",
                            backText: "不同 cultures 的音阶体系塑造了截然不同的听觉审美与情感表达。",
                            hex: "#4ECDC4", symbol: "music.note", isFavorite: false),
        FlipCardGalleryCard(title: "时间", subtitle: "Time", frontText: "最重要的维度",
                            backText: "原子钟的误差可达数千万年一秒，是现代导航系统的基石。",
                            hex: "#45B7D1", symbol: "clock.fill", isFavorite: false)
    ]
}

// MARK: - 设置（持久化）

struct FlipCardGallerySettings: Codable {
    var axis: String
    var perspective: Double
    var duration: Double
    var columns: Int
    var corner: Double
    var spacing: Double
    var shadow: Double
}

// MARK: - Store

@MainActor
final class FlipCardGalleryStore: ObservableObject {
    @Published var cards: [FlipCardGalleryCard] = FlipCardGalleryCore.sampleCards
    @Published var axis: FlipCardGalleryAxis = .horizontal
    @Published var perspective: Double = 0.6
    @Published var duration: Double = 0.6
    @Published var columns: Int = 2
    @Published var corner: Double = 22
    @Published var spacing: Double = 16
    @Published var shadow: Double = 10
    @Published var query: String = ""
    @Published var flippedIDs: Set<UUID> = []

    private let cardsKey = "com.deepseek.flipcard.cards.v1"
    private let settingsKey = "com.deepseek.flipcard.settings.v1"

    init() {
        load()
    }

    /// 收藏置顶 + 关键词过滤
    var visibleCards: [FlipCardGalleryCard] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matched: [FlipCardGalleryCard]
        if q.isEmpty {
            matched = cards
        } else {
            matched = cards.filter { card in
                card.title.lowercased().contains(q)
                    || card.subtitle.lowercased().contains(q)
                    || card.frontText.lowercased().contains(q)
                    || card.backText.lowercased().contains(q)
            }
        }
        return matched.sorted { lhs, rhs in
            if lhs.isFavorite == rhs.isFavorite { return false }
            return lhs.isFavorite
        }
    }

    func isFlipped(_ id: UUID) -> Bool { flippedIDs.contains(id) }

    func toggleFlip(_ id: UUID) {
        if flippedIDs.contains(id) {
            flippedIDs.remove(id)
        } else {
            flippedIDs.insert(id)
        }
    }

    func flipAll() {
        if flippedIDs.count == cards.count {
            flippedIDs.removeAll()
        } else {
            flippedIDs = Set(cards.map { $0.id })
        }
    }

    func randomFlip() {
        guard let card = cards.randomElement() else { return }
        toggleFlip(card.id)
    }

    func addCard(_ card: FlipCardGalleryCard) {
        cards.insert(card, at: 0)
        save()
    }

    func deleteCard(_ id: UUID) {
        cards.removeAll { $0.id == id }
        flippedIDs.remove(id)
        save()
    }

    func updateCard(_ card: FlipCardGalleryCard) {
        guard let index = cards.firstIndex(where: { $0.id == card.id }) else { return }
        cards[index] = card
        save()
    }

    /// 收藏并置顶；再次点击取消收藏
    func toggleFavorite(_ id: UUID) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[index].isFavorite.toggle()
        if cards[index].isFavorite {
            let pinned = cards.remove(at: index)
            cards.insert(pinned, at: 0)
        }
        save()
    }

    func save() {
        if let data = try? JSONEncoder().encode(cards) {
            UserDefaults.standard.set(data, forKey: cardsKey)
        }
        let settings = FlipCardGallerySettings(
            axis: axis.rawValue,
            perspective: perspective,
            duration: duration,
            columns: columns,
            corner: corner,
            spacing: spacing,
            shadow: shadow
        )
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: cardsKey),
           let decoded = try? JSONDecoder().decode([FlipCardGalleryCard].self, from: data),
           !decoded.isEmpty {
            cards = decoded
        }
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let s = try? JSONDecoder().decode(FlipCardGallerySettings.self, from: data) {
            axis = FlipCardGalleryAxis(rawValue: s.axis) ?? .horizontal
            perspective = min(max(s.perspective, 0.2), 1.0)
            duration = min(max(s.duration, 0.15), 1.5)
            columns = min(max(s.columns, 2), 4)
            corner = min(max(s.corner, 0), 40)
            spacing = min(max(s.spacing, 4), 32)
            shadow = min(max(s.shadow, 0), 30)
        }
    }
}
