import Foundation
import CoreGraphics

// MARK: - 卡片配色

/// 磁吸网格卡片可选配色：以 RGB 分量存储，避免 Core 层依赖 SwiftUI.Color
enum MagneticGridColor: String, Codable, CaseIterable, Identifiable {
    case indigo
    case teal
    case orange
    case pink
    case green
    case purple

    var id: String { rawValue }

    /// 中文名称
    var label: String {
        switch self {
        case .indigo: return "靛蓝"
        case .teal: return "青绿"
        case .orange: return "暖橙"
        case .pink: return "玫粉"
        case .green: return "草绿"
        case .purple: return "紫罗兰"
        }
    }

    /// 红色分量（0...1）
    var redComponent: Double {
        switch self {
        case .indigo: return 0.35
        case .teal: return 0.16
        case .orange: return 0.95
        case .pink: return 0.88
        case .green: return 0.36
        case .purple: return 0.58
        }
    }

    /// 绿色分量（0...1）
    var greenComponent: Double {
        switch self {
        case .indigo: return 0.34
        case .teal: return 0.66
        case .orange: return 0.55
        case .pink: return 0.36
        case .green: return 0.72
        case .purple: return 0.40
        }
    }

    /// 蓝色分量（0...1）
    var blueComponent: Double {
        switch self {
        case .indigo: return 0.84
        case .teal: return 0.62
        case .orange: return 0.25
        case .pink: return 0.56
        case .green: return 0.42
        case .purple: return 0.82
        }
    }
}

// MARK: - 卡片尺寸

/// 磁吸网格卡片尺寸：以占用的网格单元格数量描述
enum MagneticGridSize: String, Codable, CaseIterable, Identifiable {
    case small
    case medium
    case large

    var id: String { rawValue }

    /// 中文名称
    var label: String {
        switch self {
        case .small: return "小 · 1×1"
        case .medium: return "中 · 2×1"
        case .large: return "大 · 2×2"
        }
    }

    /// 横向占用列数
    var widthSpan: Int {
        switch self {
        case .small: return 1
        case .medium: return 2
        case .large: return 2
        }
    }

    /// 纵向占用行数
    var heightSpan: Int {
        switch self {
        case .small: return 1
        case .medium: return 1
        case .large: return 2
        }
    }
}

// MARK: - 卡片模型

/// 一张可拖拽的磁吸卡片，col/row 为左上角所在的网格坐标（从 0 开始）
struct MagneticGridCard: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var col: Int
    var row: Int
    var colorRaw: String
    var sizeRaw: String

    /// 显式构造，参数顺序与存储属性声明顺序一致，避免调用处顺序错乱
    init(id: UUID = UUID(),
         title: String,
         col: Int,
         row: Int,
         colorRaw: String,
         sizeRaw: String) {
        self.id = id
        self.title = title
        self.col = col
        self.row = row
        self.colorRaw = colorRaw
        self.sizeRaw = sizeRaw
    }

    /// 配色（读取旧数据容错回退到靛蓝）
    var color: MagneticGridColor {
        MagneticGridColor(rawValue: colorRaw) ?? .indigo
    }

    /// 尺寸（读取旧数据容错回退到小尺寸）
    var size: MagneticGridSize {
        MagneticGridSize(rawValue: sizeRaw) ?? .small
    }

    /// 位置文案
    var positionText: String {
        "第 \(col + 1) 列 · 第 \(row + 1) 行"
    }
}

// MARK: - 导出快照

/// 布局导出用的可编码快照，独立于视图状态
struct MagneticGridLayoutSnapshot: Codable {
    var cols: Int
    var rows: Int
    var spacing: Double
    var cards: [MagneticGridCard]

    /// 显式构造，参数顺序与存储属性声明顺序一致
    init(cols: Int, rows: Int, spacing: Double, cards: [MagneticGridCard]) {
        self.cols = cols
        self.rows = rows
        self.spacing = spacing
        self.cards = cards
    }
}

// MARK: - 核心状态管理

/// 磁吸拖拽网格布局实验室核心：网格配置、卡片管理、磁吸算法、统计与本地持久化
final class MagneticGridCore: ObservableObject {
    /// 全局单例，供 View 以 @StateObject 直接引用
    static let shared = MagneticGridCore()

    // MARK: @Published 状态

    /// 网格列数（2...10）
    @Published var gridCols: Int = 4
    /// 网格行数（2...10）
    @Published var gridRows: Int = 5
    /// 单元格间距（6...28 pt）
    @Published var spacing: CGFloat = 12
    /// 全部卡片
    @Published var cards: [MagneticGridCard] = []
    /// 当前选中（或正在拖动）的卡片
    @Published var selectedCardID: UUID?
    /// 是否正在拖动
    @Published var isDragActive: Bool = false
    /// 拖动预览吸附目标列
    @Published var dragPreviewCol: Int = 0
    /// 拖动预览吸附目标行
    @Published var dragPreviewRow: Int = 0
    /// 状态提示文案
    @Published var statusMessage: String = "拖动卡片，松手即可磁吸对齐网格"
    /// 累计成功吸附次数
    @Published var snapCount: Int = 0
    /// 最近一次导出的 JSON 文本
    @Published var exportedJSON: String = ""

    // MARK: 持久化键

    private let kCols = "MGL_gridCols_v1"
    private let kRows = "MGL_gridRows_v1"
    private let kSpacing = "MGL_spacing_v1"
    private let kCards = "MGL_cards_v1"
    private let kSnapCount = "MGL_snapCount_v1"

    // 单例私有构造
    private init() {
        loadFromDisk()
    }

    // MARK: - 网格配置

    /// 设置列数并重新规整卡片位置
    func setGridCols(_ cols: Int) {
        let clamped = max(2, min(10, cols))
        guard clamped != gridCols else { return }
        gridCols = clamped
        normalizeCards()
        statusMessage = "网格列数已调整为 \(clamped)"
        saveToDisk()
    }

    /// 设置行数并重新规整卡片位置
    func setGridRows(_ rows: Int) {
        let clamped = max(2, min(10, rows))
        guard clamped != gridRows else { return }
        gridRows = clamped
        normalizeCards()
        statusMessage = "网格行数已调整为 \(clamped)"
        saveToDisk()
    }

    /// 设置单元格间距
    func setSpacing(_ value: CGFloat) {
        let clamped = max(6, min(28, value))
        guard clamped != spacing else { return }
        spacing = clamped
        saveToDisk()
    }

    // MARK: - 卡片增删改

    /// 在最近的空闲单元格新增一张小卡片
    func addCard() {
        let candidate = MagneticGridCard(
            title: "卡片 \(cards.count + 1)",
            col: 0,
            row: 0,
            colorRaw: MagneticGridColor.allCases[cards.count % MagneticGridColor.allCases.count].rawValue,
            sizeRaw: MagneticGridSize.small.rawValue
        )
        let maxCol = max(0, gridCols - candidate.size.widthSpan)
        let maxRow = max(0, gridRows - candidate.size.heightSpan)
        guard let free = findFreeCell(
            for: candidate,
            preferredCol: 0,
            preferredRow: 0,
            maxCol: maxCol,
            maxRow: maxRow,
            excluding: cards
        ) else {
            statusMessage = "网格已满，先删除卡片或扩大网格"
            return
        }
        var placed = candidate
        placed.col = free.col
        placed.row = free.row
        cards.append(placed)
        selectedCardID = placed.id
        statusMessage = "已新增「\(placed.title)」，拖动它试试磁吸效果"
        saveToDisk()
    }

    /// 删除指定卡片
    func removeCard(id: UUID) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        let removed = cards.remove(at: index)
        if selectedCardID == id { selectedCardID = nil }
        statusMessage = "已删除「\(removed.title)」"
        saveToDisk()
    }

    /// 清空所有卡片
    func clearCards() {
        cards.removeAll()
        selectedCardID = nil
        isDragActive = false
        statusMessage = "已清空全部卡片"
        saveToDisk()
    }

    /// 重置为默认布局
    func resetLayout() {
        gridCols = 4
        gridRows = 5
        spacing = 12
        cards = defaultCards()
        selectedCardID = nil
        isDragActive = false
        snapCount = 0
        statusMessage = "已恢复默认布局"
        saveToDisk()
    }

    /// 选中一张卡片
    func selectCard(id: UUID) {
        selectedCardID = id
    }

    /// 修改卡片标题
    func setCardTitle(id: UUID, title: String) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmed.isEmpty ? "未命名" : String(trimmed.prefix(12))
        guard cards[index].title != finalTitle else { return }
        cards[index].title = finalTitle
        saveToDisk()
    }

    /// 设置卡片配色
    func setCardColor(id: UUID, color: MagneticGridColor) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        guard cards[index].colorRaw != color.rawValue else { return }
        cards[index].colorRaw = color.rawValue
        statusMessage = "配色已切换为\(color.label)"
        saveToDisk()
    }

    /// 循环切换卡片尺寸（小 → 中 → 大 → 小），切换后自动避让重叠卡片
    func cycleSize(id: UUID) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        let all = MagneticGridSize.allCases
        let current = cards[index].size
        guard let currentIndex = all.firstIndex(of: current) else { return }
        let next = all[(currentIndex + 1) % all.count]
        cards[index].sizeRaw = next.rawValue
        normalizeCards()
        statusMessage = "尺寸已切换为\(next.label)"
        saveToDisk()
    }

    // MARK: - 拖拽与磁吸

    /// 开始拖动：标记状态并选中该卡片
    func beginDrag(cardID: UUID) {
        isDragActive = true
        selectedCardID = cardID
        statusMessage = "正在拖动，虚线框为磁吸落点"
    }

    /// 拖动过程中更新预览落点
    func updateDragPreview(for card: MagneticGridCard,
                           translation: CGSize,
                           cellWidth: CGFloat,
                           cellHeight: CGFloat,
                           spacing: CGFloat) {
        let target = snapTarget(
            for: card,
            translation: translation,
            cellWidth: cellWidth,
            cellHeight: cellHeight,
            spacing: spacing
        )
        dragPreviewCol = target.col
        dragPreviewRow = target.row
    }

    /// 结束拖动：记录吸附统计
    func endDrag(snappedTo target: (col: Int, row: Int)) {
        isDragActive = false
        snapCount += 1
        statusMessage = "已磁吸到第 \(target.col + 1) 列 · 第 \(target.row + 1) 行（累计 \(snapCount) 次）"
        saveToDisk()
    }

    /// 将手指位移换算为网格坐标偏移，并寻找最近的空闲落点
    func snapTarget(for card: MagneticGridCard,
                    translation: CGSize,
                    cellWidth: CGFloat,
                    cellHeight: CGFloat,
                    spacing: CGFloat) -> (col: Int, row: Int) {
        let stepX = max(1, cellWidth + spacing)
        let stepY = max(1, cellHeight + spacing)
        let colDelta = Int(round(translation.width / stepX))
        let rowDelta = Int(round(translation.height / stepY))
        let maxCol = max(0, gridCols - card.size.widthSpan)
        let maxRow = max(0, gridRows - card.size.heightSpan)
        let preferredCol = min(max(0, card.col + colDelta), maxCol)
        let preferredRow = min(max(0, card.row + rowDelta), maxRow)
        let others = cards.filter { $0.id != card.id }

        if isCellFree(
            col: preferredCol,
            row: preferredRow,
            widthSpan: card.size.widthSpan,
            heightSpan: card.size.heightSpan,
            excluding: others
        ) {
            return (preferredCol, preferredRow)
        }
        if let free = findFreeCell(
            for: card,
            preferredCol: preferredCol,
            preferredRow: preferredRow,
            maxCol: maxCol,
            maxRow: maxRow,
            excluding: others
        ) {
            return free
        }
        // 极端情况下（网格被占满）回退到原位
        return (card.col, card.row)
    }

    /// 直接把卡片移动到指定网格坐标
    func moveCard(id: UUID, toCol: Int, toRow: Int) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[index].col = toCol
        cards[index].row = toRow
    }

    // MARK: - 磁吸算法辅助

    /// 判断给定矩形区域是否空闲（不与其他卡片重叠且不越界）
    private func isCellFree(col: Int,
                            row: Int,
                            widthSpan: Int,
                            heightSpan: Int,
                            excluding others: [MagneticGridCard]) -> Bool {
        guard col >= 0, row >= 0,
              col + widthSpan <= gridCols,
              row + heightSpan <= gridRows else { return false }
        for other in others {
            let otherW = other.size.widthSpan
            let otherH = other.size.heightSpan
            let overlapX = col < other.col + otherW && other.col < col + widthSpan
            let overlapY = row < other.row + otherH && other.row < row + heightSpan
            if overlapX && overlapY { return false }
        }
        return true
    }

    /// 以首选坐标为中心做方形螺旋搜索，返回距离最近的空闲落点
    private func findFreeCell(for card: MagneticGridCard,
                              preferredCol: Int,
                              preferredRow: Int,
                              maxCol: Int,
                              maxRow: Int,
                              excluding others: [MagneticGridCard]) -> (col: Int, row: Int)? {
        let widthSpan = card.size.widthSpan
        let heightSpan = card.size.heightSpan
        if isCellFree(
            col: preferredCol,
            row: preferredRow,
            widthSpan: widthSpan,
            heightSpan: heightSpan,
            excluding: others
        ) {
            return (preferredCol, preferredRow)
        }
        guard maxCol >= 0, maxRow >= 0 else { return nil }
        let radiusLimit = max(maxCol, maxRow)
        for radius in 1...radiusLimit {
            var best: (col: Int, row: Int)?
            var bestDistance = Int.max
            for c in 0...maxCol {
                for r in 0...maxRow {
                    let dc = abs(c - preferredCol)
                    let dr = abs(r - preferredRow)
                    guard max(dc, dr) == radius else { continue }
                    guard isCellFree(
                        col: c,
                        row: r,
                        widthSpan: widthSpan,
                        heightSpan: heightSpan,
                        excluding: others
                    ) else { continue }
                    let distance = dc + dr
                    if distance < bestDistance {
                        bestDistance = distance
                        best = (c, r)
                    }
                }
            }
            if let found = best { return found }
        }
        return nil
    }

    /// 网格配置变化后，裁剪越界卡片并消除重叠
    private func normalizeCards() {
        var result: [MagneticGridCard] = []
        for original in cards {
            var card = original
            let w = min(card.size.widthSpan, gridCols)
            let h = min(card.size.heightSpan, gridRows)
            let maxCol = max(0, gridCols - w)
            let maxRow = max(0, gridRows - h)
            card.col = min(max(0, card.col), maxCol)
            card.row = min(max(0, card.row), maxRow)

            let free = isCellFree(
                col: card.col,
                row: card.row,
                widthSpan: card.size.widthSpan,
                heightSpan: card.size.heightSpan,
                excluding: result
            )
            if free {
                result.append(card)
            } else if let relocated = findFreeCell(
                for: card,
                preferredCol: card.col,
                preferredRow: card.row,
                maxCol: maxCol,
                maxRow: maxRow,
                excluding: result
            ) {
                card.col = relocated.col
                card.row = relocated.row
                result.append(card)
            }
            // 实在放不下的卡片会被丢弃
        }
        cards = result
        if let selected = selectedCardID, !cards.contains(where: { $0.id == selected }) {
            selectedCardID = nil
        }
    }

    // MARK: - 默认布局

    /// 生成默认的 6 张卡片
    private func defaultCards() -> [MagneticGridCard] {
        let specs: [(String, Int, Int, MagneticGridColor, MagneticGridSize)] = [
            ("灵感", 0, 0, .indigo, .large),
            ("待办", 2, 0, .teal, .medium),
            ("速记", 3, 1, .orange, .small),
            ("收藏", 0, 2, .pink, .small),
            ("项目", 1, 2, .green, .medium),
            ("归档", 3, 3, .purple, .small)
        ]
        var result: [MagneticGridCard] = []
        for spec in specs {
            let card = MagneticGridCard(
                title: spec.0,
                col: spec.1,
                row: spec.2,
                colorRaw: spec.3.rawValue,
                sizeRaw: spec.4.rawValue
            )
            let maxCol = max(0, gridCols - spec.4.widthSpan)
            let maxRow = max(0, gridRows - spec.4.heightSpan)
            let preferredCol = min(max(0, spec.1), maxCol)
            let preferredRow = min(max(0, spec.2), maxRow)
            if let free = findFreeCell(
                for: card,
                preferredCol: preferredCol,
                preferredRow: preferredRow,
                maxCol: maxCol,
                maxRow: maxRow,
                excluding: result
            ) {
                var placed = card
                placed.col = free.col
                placed.row = free.row
                result.append(placed)
            }
        }
        return result
    }

    // MARK: - 统计

    /// 网格单元格总数
    var totalCells: Int {
        gridCols * gridRows
    }

    /// 已被卡片占用的单元格数
    var occupiedCells: Int {
        cards.reduce(0) { $0 + $1.size.widthSpan * $1.size.heightSpan }
    }

    /// 填充率（0...1）
    var fillRate: Double {
        guard totalCells > 0 else { return 0 }
        return min(1, Double(occupiedCells) / Double(totalCells))
    }

    /// 当前选中的卡片
    var selectedCard: MagneticGridCard? {
        guard let id = selectedCardID else { return nil }
        return cards.first { $0.id == id }
    }

    // MARK: - 导出

    /// 生成当前布局的 JSON 文本并缓存到 exportedJSON
    func generateExportJSON() -> String {
        let snapshot = MagneticGridLayoutSnapshot(
            cols: gridCols,
            rows: gridRows,
            spacing: Double(spacing),
            cards: cards
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot),
              let text = String(data: data, encoding: .utf8) else {
            exportedJSON = "{}"
            return exportedJSON
        }
        exportedJSON = text
        statusMessage = "已生成布局 JSON（\(cards.count) 张卡片）"
        return text
    }

    // MARK: - 本地持久化

    /// 从 UserDefaults 读取配置与卡片
    private func loadFromDisk() {
        let defaults = UserDefaults.standard
        let storedCols = defaults.integer(forKey: kCols)
        gridCols = (2...10).contains(storedCols) ? storedCols : 4
        let storedRows = defaults.integer(forKey: kRows)
        gridRows = (2...10).contains(storedRows) ? storedRows : 5
        let storedSpacing = defaults.double(forKey: kSpacing)
        spacing = (6...28).contains(storedSpacing) ? CGFloat(storedSpacing) : 12
        snapCount = max(0, defaults.integer(forKey: kSnapCount))

        if let data = defaults.data(forKey: kCards),
           let list = try? JSONDecoder().decode([MagneticGridCard].self, from: data) {
            cards = list
            normalizeCards()
        } else {
            cards = defaultCards()
        }
    }

    /// 写入 UserDefaults
    private func saveToDisk() {
        let defaults = UserDefaults.standard
        defaults.set(gridCols, forKey: kCols)
        defaults.set(gridRows, forKey: kRows)
        defaults.set(Double(spacing), forKey: kSpacing)
        defaults.set(snapCount, forKey: kSnapCount)
        if let data = try? JSONEncoder().encode(cards) {
            defaults.set(data, forKey: kCards)
        }
    }
}
