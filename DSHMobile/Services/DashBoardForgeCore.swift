import Foundation
import SwiftUI

// ============================================================================
// DashBoardForgeCore.swift
// DSHMobile · 可定制数据仪表盘（部件化可组合仪表盘 + 自定义本地数据源）
// 纯 Swift / Foundation / SwiftUI，无第三方依赖，Xcode 16.4 + iOS 17。
// 所有自定义类型均带 DashBoardForge 前缀，避免全局命名空间冲突。
// ============================================================================

// MARK: - 颜色工具（唯一命名，避免与工程内 init(hex:) 冲突）

struct DashBoardForgeColorBox {
    static func color(hex: String) -> Color {
        var raw = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 6, let value = Int(raw, radix: 16) else { return Color.gray }
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        return Color(red: red, green: green, blue: blue)
    }

    static func normalized(hex: String) -> String {
        var raw = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 6, Int(raw, radix: 16) != nil else { return "#4F7CFF" }
        return "#" + raw.uppercased()
    }
}

// MARK: - 预设色板

struct DashBoardForgeSwatch: Identifiable, Hashable {
    let id: String
    let name: String
    let hex: String
}

enum DashBoardForgePalette {
    static let swatches: [DashBoardForgeSwatch] = [
        DashBoardForgeSwatch(id: "indigo", name: "靛蓝", hex: "#4F7CFF"),
        DashBoardForgeSwatch(id: "teal", name: "青碧", hex: "#00B8A9"),
        DashBoardForgeSwatch(id: "green", name: "森绿", hex: "#34A853"),
        DashBoardForgeSwatch(id: "amber", name: "琥珀", hex: "#F5A623"),
        DashBoardForgeSwatch(id: "coral", name: "珊瑚", hex: "#FF6B6B"),
        DashBoardForgeSwatch(id: "purple", name: "紫罗兰", hex: "#9B6BFF"),
        DashBoardForgeSwatch(id: "pink", name: "樱粉", hex: "#FF6FA5"),
        DashBoardForgeSwatch(id: "slate", name: "石板", hex: "#64748B")
    ]
}

// MARK: - 部件类型

enum DashBoardForgeWidgetKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case numberMetric
    case progressRing
    case miniLine
    case barChart
    case todoCount
    case quote

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .numberMetric: return "数字指标"
        case .progressRing: return "进度环"
        case .miniLine: return "迷你折线"
        case .barChart: return "柱状分布"
        case .todoCount: return "待办计数"
        case .quote: return "激励语"
        }
    }

    var symbol: String {
        switch self {
        case .numberMetric: return "number"
        case .progressRing: return "circle.circle"
        case .miniLine: return "chart.xyaxis.line"
        case .barChart: return "chart.bar.fill"
        case .todoCount: return "checkmark.circle"
        case .quote: return "quote.bubble"
        }
    }

    var hint: String {
        switch self {
        case .numberMetric: return "单个数值 + 环比备注"
        case .progressRing: return "数值 / 目标形成圆环"
        case .miniLine: return "一组数值连成趋势线"
        case .barChart: return "一组数值绘制柱形"
        case .todoCount: return "已完成 / 总数"
        case .quote: return "随机激励短句"
        }
    }
}

// MARK: - 主题

enum DashBoardForgeTheme: String, Codable, CaseIterable, Identifiable, Hashable {
    case ocean
    case sunset
    case forest
    case midnight
    case candy
    case paper

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ocean: return "深海蓝"
        case .sunset: return "落日橙"
        case .forest: return "森林绿"
        case .midnight: return "暗夜紫"
        case .candy: return "糖果粉"
        case .paper: return "纸张白"
        }
    }

    var accentHex: String {
        switch self {
        case .ocean: return "#4F7CFF"
        case .sunset: return "#F5873C"
        case .forest: return "#2FA36B"
        case .midnight: return "#9B6BFF"
        case .candy: return "#FF6FA5"
        case .paper: return "#334155"
        }
    }

    var topHex: String {
        switch self {
        case .ocean: return "#EAF1FF"
        case .sunset: return "#FFF1E6"
        case .forest: return "#E7F6EE"
        case .midnight: return "#242139"
        case .candy: return "#FFF0F5"
        case .paper: return "#F7F7F5"
        }
    }

    var bottomHex: String {
        switch self {
        case .ocean: return "#F7FAFF"
        case .sunset: return "#FFFAF4"
        case .forest: return "#F5FCF8"
        case .midnight: return "#141222"
        case .candy: return "#FFF9FB"
        case .paper: return "#FFFFFF"
        }
    }

    var cardHex: String {
        switch self {
        case .midnight: return "#34304F"
        default: return "#FFFFFF"
        }
    }

    var foregroundHex: String {
        switch self {
        case .midnight: return "#F2F0FF"
        default: return "#1F2937"
        }
    }

    var isDark: Bool { self == .midnight }
}

// MARK: - 部件模型

struct DashBoardForgeWidget: Codable, Identifiable, Hashable {
    var id: UUID
    var kind: DashBoardForgeWidgetKind
    var title: String
    var value: Double
    var target: Double
    var colorHex: String
    var series: [Double]
    var note: String
    var isEnabled: Bool

    /// 进度比例（0...1），供进度环 / 待办计数共用。
    var progress: Double {
        let safeTarget = max(target, 1e-6)
        return min(max(value / safeTarget, 0), 1)
    }
}

// MARK: - 整体配置（可导出 / 导入）

struct DashBoardForgeConfig: Codable {
    var schemaVersion: Int
    var dashboardTitle: String
    var theme: DashBoardForgeTheme
    var columnCount: Int
    var widgets: [DashBoardForgeWidget]
    var updatedAt: Date
}

// MARK: - 配置错误

enum DashBoardForgeConfigError: Error, LocalizedError {
    case emptyData
    case decodeFailed
    case versionTooNew

    var errorDescription: String? {
        switch self {
        case .emptyData: return "配置内容为空"
        case .decodeFailed: return "配置格式无法识别"
        case .versionTooNew: return "配置版本高于当前 App，无法导入"
        }
    }
}

// MARK: - 核心逻辑层

final class DashBoardForgeCore: ObservableObject {
    static let shared = DashBoardForgeCore()

    private static let defaultsKey = "DashBoardForge.config.v1"
    private static let currentSchemaVersion = 1
    private let defaults = UserDefaults.standard

    @Published var config: DashBoardForgeConfig {
        didSet { persist() }
    }
    @Published var searchText: String = ""
    @Published var draggingWidgetID: UUID?
    @Published var lastMessage: String = ""

    // MARK: 初始化

    private init() {
        if let data = defaults.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode(DashBoardForgeConfig.self, from: data),
           decoded.schemaVersion <= Self.currentSchemaVersion {
            config = decoded
        } else {
            config = Self.defaultConfig()
        }
    }

    // MARK: 持久化

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(config) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }

    // MARK: 默认数据

    static func makeWidget(
        kind: DashBoardForgeWidgetKind,
        title: String? = nil,
        value: Double? = nil,
        target: Double? = nil,
        colorHex: String? = nil,
        series: [Double]? = nil,
        note: String? = nil
    ) -> DashBoardForgeWidget {
        let accent = colorHex ?? DashBoardForgePalette.swatches[0].hex
        switch kind {
        case .numberMetric:
            return DashBoardForgeWidget(
                id: UUID(), kind: .numberMetric,
                title: title ?? "今日活跃用户",
                value: value ?? 12840, target: target ?? 20000,
                colorHex: accent, series: [], note: note ?? "较昨日 +12.4%",
                isEnabled: true)
        case .progressRing:
            return DashBoardForgeWidget(
                id: UUID(), kind: .progressRing,
                title: title ?? "季度目标完成度",
                value: value ?? 68, target: target ?? 100,
                colorHex: accent, series: [], note: note ?? "",
                isEnabled: true)
        case .miniLine:
            return DashBoardForgeWidget(
                id: UUID(), kind: .miniLine,
                title: title ?? "近 7 日趋势",
                value: value ?? 0, target: target ?? 0,
                colorHex: accent,
                series: series ?? [32, 41, 38, 55, 49, 67, 72],
                note: note ?? "单位：自定义", isEnabled: true)
        case .barChart:
            return DashBoardForgeWidget(
                id: UUID(), kind: .barChart,
                title: title ?? "渠道分布",
                value: value ?? 0, target: target ?? 0,
                colorHex: accent,
                series: series ?? [24, 38, 31, 52, 44, 29],
                note: note ?? "6 个分组", isEnabled: true)
        case .todoCount:
            return DashBoardForgeWidget(
                id: UUID(), kind: .todoCount,
                title: title ?? "今日待办",
                value: value ?? 3, target: target ?? 8,
                colorHex: accent, series: [], note: note ?? "手动录入进度",
                isEnabled: true)
        case .quote:
            return DashBoardForgeWidget(
                id: UUID(), kind: .quote,
                title: title ?? "每日激励",
                value: 0, target: 0, colorHex: accent, series: [],
                note: note ?? "把复杂留给自己，把简单交给用户。",
                isEnabled: true)
        }
    }

    static func defaultConfig() -> DashBoardForgeConfig {
        DashBoardForgeConfig(
            schemaVersion: currentSchemaVersion,
            dashboardTitle: "我的数据驾驶舱",
            theme: .ocean,
            columnCount: 2,
            widgets: [
                makeWidget(kind: .numberMetric),
                makeWidget(kind: .progressRing, colorHex: "#00B8A9"),
                makeWidget(kind: .miniLine, colorHex: "#9B6BFF"),
                makeWidget(kind: .barChart, colorHex: "#F5A623"),
                makeWidget(kind: .todoCount, colorHex: "#34A853"),
                makeWidget(kind: .quote, colorHex: "#FF6FA5")
            ],
            updatedAt: Date())
    }

    static let quotePool: [String] = [
        "把复杂留给自己，把简单交给用户。",
        "先完成，再完美。",
        "每一次小步迭代，都是向目标靠近。",
        "数据不会说谎，洞察源于好奇。",
        "专注当下的一件事，效率自然生长。",
        "缓慢但坚定，胜过焦躁的狂奔。",
        "记录即管理，可见即可控。",
        "今天的一点点，是明天的大不同。"
    ]

    // MARK: 查询 / 统计

    var enabledWidgets: [DashBoardForgeWidget] {
        config.widgets.filter(\.isEnabled)
    }

    var filteredWidgets: [DashBoardForgeWidget] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return config.widgets }
        return config.widgets.filter { widget in
            widget.title.localizedCaseInsensitiveContains(query)
                || widget.kind.displayName.localizedCaseInsensitiveContains(query)
        }
    }

    var averageProgress: Double {
        let measurable = config.widgets.filter { $0.kind == .progressRing || $0.kind == .todoCount }
        guard !measurable.isEmpty else { return 0 }
        return measurable.reduce(0.0) { $0 + $1.progress } / Double(measurable.count)
    }

    var chartWidgetCount: Int {
        config.widgets.filter { $0.kind == .miniLine || $0.kind == .barChart }.count
    }

    func widget(with id: UUID) -> DashBoardForgeWidget? {
        config.widgets.first { $0.id == id }
    }

    // MARK: 增删改

    func addWidget(kind: DashBoardForgeWidgetKind) {
        var widget = Self.makeWidget(kind: kind)
        widget.colorHex = config.theme.accentHex
        config.widgets.append(widget)
        lastMessage = "已添加「\(kind.displayName)」部件"
    }

    func removeWidget(id: UUID) {
        guard let index = config.widgets.firstIndex(where: { $0.id == id }) else { return }
        let name = config.widgets[index].title
        config.widgets.remove(at: index)
        lastMessage = "已删除「\(name)」"
    }

    func duplicateWidget(id: UUID) {
        guard var widget = widget(with: id),
              let index = config.widgets.firstIndex(where: { $0.id == id }) else { return }
        widget.id = UUID()
        widget.title = widget.title + " 副本"
        config.widgets.insert(widget, at: min(index + 1, config.widgets.count))
        lastMessage = "已复制部件"
    }

    func toggleEnabled(id: UUID) {
        guard let index = config.widgets.firstIndex(where: { $0.id == id }) else { return }
        config.widgets[index].isEnabled.toggle()
    }

    // MARK: 排序（拖拽 + 上移下移）

    func moveWidget(sourceID: UUID, targetID: UUID) {
        guard sourceID != targetID,
              let from = config.widgets.firstIndex(where: { $0.id == sourceID }),
              let to = config.widgets.firstIndex(where: { $0.id == targetID }) else { return }
        let moved = config.widgets.remove(at: from)
        config.widgets.insert(moved, at: to)
        draggingWidgetID = nil
    }

    func moveWidget(id: UUID, offset: Int) {
        guard let from = config.widgets.firstIndex(where: { $0.id == id }) else { return }
        let to = from + offset
        guard to >= 0, to < config.widgets.count else { return }
        let moved = config.widgets.remove(at: from)
        config.widgets.insert(moved, at: to)
    }

    func shuffleWidgets() {
        config.widgets.shuffle()
        lastMessage = "已随机重排部件"
    }

    // MARK: 数值 / 配置更新

    func adjustValue(id: UUID, delta: Double) {
        guard let index = config.widgets.firstIndex(where: { $0.id == id }) else { return }
        let next = config.widgets[index].value + delta
        config.widgets[index].value = max(0, next.rounded(.toNearestOrAwayFromZero))
    }

    func updateWidget(
        id: UUID,
        title: String,
        value: Double,
        target: Double,
        colorHex: String,
        series: [Double],
        note: String
    ) {
        guard let index = config.widgets.firstIndex(where: { $0.id == id }) else { return }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        config.widgets[index].title = cleanTitle.isEmpty ? "未命名部件" : cleanTitle
        config.widgets[index].value = max(0, value)
        config.widgets[index].target = max(0, target)
        config.widgets[index].colorHex = DashBoardForgeColorBox.normalized(hex: colorHex)
        config.widgets[index].series = Array(series.prefix(16))
        config.widgets[index].note = note
        lastMessage = "「\(config.widgets[index].title)」已保存"
    }

    func resetWidget(id: UUID) {
        guard let index = config.widgets.firstIndex(where: { $0.id == id }) else { return }
        config.widgets[index] = Self.makeWidget(kind: config.widgets[index].kind)
        lastMessage = "部件已恢复默认"
    }

    func randomizeQuote(id: UUID) {
        guard let index = config.widgets.firstIndex(where: { $0.id == id }),
              config.widgets[index].kind == .quote else { return }
        config.widgets[index].note = Self.quotePool.randomElement() ?? Self.quotePool[0]
    }

    func setTitle(_ title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        config.dashboardTitle = clean.isEmpty ? "未命名仪表盘" : clean
    }

    func setTheme(_ theme: DashBoardForgeTheme) {
        config.theme = theme
        lastMessage = "主题已切换为「\(theme.name)」"
    }

    func setColumnCount(_ count: Int) {
        config.columnCount = min(max(count, 1), 3)
    }

    func resetAll() {
        config = Self.defaultConfig()
        searchText = ""
        lastMessage = "已恢复初始仪表盘"
    }

    // MARK: 导出 / 导入

    func exportJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(config),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    @discardableResult
    func importJSON(_ text: String) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            lastMessage = DashBoardForgeConfigError.emptyData.localizedDescription
            return false
        }
        return importData(Data(text.utf8))
    }

    @discardableResult
    func importData(_ data: Data) -> Bool {
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let incoming = try decoder.decode(DashBoardForgeConfig.self, from: data)
            guard incoming.schemaVersion <= Self.currentSchemaVersion else {
                throw DashBoardForgeConfigError.versionTooNew
            }
            var normalized = incoming
            normalized.schemaVersion = Self.currentSchemaVersion
            normalized.columnCount = min(max(normalized.columnCount, 1), 3)
            if normalized.widgets.isEmpty {
                normalized.widgets = Self.defaultConfig().widgets
            }
            config = normalized
            searchText = ""
            lastMessage = "导入成功，共 \(config.widgets.count) 个部件"
            return true
        } catch let error as DashBoardForgeConfigError {
            lastMessage = error.localizedDescription
            return false
        } catch {
            lastMessage = DashBoardForgeConfigError.decodeFailed.localizedDescription
            return false
        }
    }
}
