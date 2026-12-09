import SwiftUI
import Foundation

// MARK: - 小组件尺寸
enum WidgetLabSize: String, Codable, CaseIterable, Identifiable {
    case small
    case medium
    case large

    var id: String { rawValue }

    /// 中文名称
    var name: String {
        switch self {
        case .small: return "小"
        case .medium: return "中"
        case .large: return "大"
        }
    }

    /// 尺寸说明
    var desc: String {
        switch self {
        case .small: return "方形"
        case .medium: return "横条"
        case .large: return "大图"
        }
    }

    /// 预览卡片宽高比
    var aspectRatio: CGFloat {
        switch self {
        case .small: return 1.0
        case .medium: return 2.0
        case .large: return 1.0
        }
    }

    /// 网格自适应最小宽度
    var gridMinWidth: CGFloat {
        switch self {
        case .small: return 135
        case .medium: return 260
        case .large: return 260
        }
    }
}

// MARK: - 小组件内容类型
enum WidgetLabContentType: String, Codable, CaseIterable, Identifiable {
    case title
    case value
    case chart
    case progress

    var id: String { rawValue }

    /// 中文名称
    var name: String {
        switch self {
        case .title: return "标题"
        case .value: return "数值"
        case .chart: return "图表"
        case .progress: return "进度"
        }
    }

    /// 图标名
    var icon: String {
        switch self {
        case .title: return "textformat.size"
        case .value: return "number"
        case .chart: return "chart.bar.fill"
        case .progress: return "circle.dashed"
        }
    }
}

// MARK: - 配色主题
enum WidgetLabTheme: String, Codable, CaseIterable, Identifiable {
    case ocean
    case sunset
    case forest
    case violet
    case midnight

    var id: String { rawValue }

    /// 中文名称
    var name: String {
        switch self {
        case .ocean: return "深海蓝"
        case .sunset: return "暖阳橙"
        case .forest: return "森林绿"
        case .violet: return "星云紫"
        case .midnight: return "午夜黑"
        }
    }

    /// 主色
    var accent: Color {
        switch self {
        case .ocean: return Color(red: 0.25, green: 0.64, blue: 0.98)
        case .sunset: return Color(red: 1.00, green: 0.58, blue: 0.24)
        case .forest: return Color(red: 0.30, green: 0.82, blue: 0.55)
        case .violet: return Color(red: 0.68, green: 0.48, blue: 0.98)
        case .midnight: return Color(red: 0.62, green: 0.68, blue: 0.78)
        }
    }

    /// 卡片背景渐变
    var surface: LinearGradient {
        let colors: [Color]
        switch self {
        case .ocean:
            colors = [Color(red: 0.08, green: 0.18, blue: 0.34), Color(red: 0.04, green: 0.10, blue: 0.20)]
        case .sunset:
            colors = [Color(red: 0.42, green: 0.16, blue: 0.06), Color(red: 0.20, green: 0.07, blue: 0.04)]
        case .forest:
            colors = [Color(red: 0.06, green: 0.26, blue: 0.18), Color(red: 0.03, green: 0.14, blue: 0.10)]
        case .violet:
            colors = [Color(red: 0.22, green: 0.11, blue: 0.40), Color(red: 0.10, green: 0.05, blue: 0.22)]
        case .midnight:
            colors = [Color(red: 0.14, green: 0.16, blue: 0.20), Color(red: 0.06, green: 0.07, blue: 0.10)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// 主色渐变（用于图标底）
    var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accent, accent.opacity(0.65)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

// MARK: - 动态岛形态
enum WidgetLabIslandState: String, Codable, CaseIterable, Identifiable {
    case compact
    case expanded
    case notification

    var id: String { rawValue }

    /// 中文名称
    var name: String {
        switch self {
        case .compact: return "紧凑"
        case .expanded: return "扩展"
        case .notification: return "通知"
        }
    }
}

// MARK: - 小组件配置
struct WidgetLabConfig: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var value: String
    var content: WidgetLabContentType
    var size: WidgetLabSize
    var progress: Double
    var chartPoints: [Double]

    /// 构造参数按声明顺序，默认值参数放最后
    init(
        title: String,
        value: String,
        content: WidgetLabContentType,
        size: WidgetLabSize,
        progress: Double,
        chartPoints: [Double],
        id: UUID = UUID()
    ) {
        self.id = id
        self.title = title
        self.value = value
        self.content = content
        self.size = size
        self.progress = progress
        self.chartPoints = chartPoints
    }

    /// 生成一组随机图表数据
    static func randomPoints() -> [Double] {
        var result: [Double] = []
        for _ in 0..<7 {
            result.append(Double.random(in: 0.2...1.0))
        }
        return result
    }
}

// MARK: - 持久化快照
struct WidgetLabSnapshot: Codable {
    var configs: [WidgetLabConfig]
    var theme: WidgetLabTheme
    var selectedSize: WidgetLabSize
    var islandState: WidgetLabIslandState
    var islandTitle: String
    var islandMessage: String
}

// MARK: - 核心状态管理
class WidgetLabCore: ObservableObject {
    @Published var configs: [WidgetLabConfig] = []
    @Published var theme: WidgetLabTheme = .ocean
    @Published var selectedSize: WidgetLabSize = .small
    @Published var islandState: WidgetLabIslandState = .compact
    @Published var islandTitle: String = "正在播放"
    @Published var islandMessage: String = "DeepSeek · 深度思考中"

    private let storageKey = "WidgetLabSnapshot.v1"

    init() {
        load()
    }

    // MARK: 默认数据
    static func defaultConfigs() -> [WidgetLabConfig] {
        return [
            WidgetLabConfig(
                title: "今日步数",
                value: "8,432 步",
                content: .value,
                size: .small,
                progress: 0.70,
                chartPoints: [0.3, 0.5, 0.4, 0.8, 0.6, 0.9, 0.7]
            ),
            WidgetLabConfig(
                title: "专注时长",
                value: "2.5 小时",
                content: .progress,
                size: .small,
                progress: 0.62,
                chartPoints: [0.4, 0.6, 0.5, 0.7, 0.5, 0.8, 0.6]
            ),
            WidgetLabConfig(
                title: "一周趋势",
                value: "稳步上升",
                content: .chart,
                size: .medium,
                progress: 0.55,
                chartPoints: [0.2, 0.45, 0.35, 0.7, 0.55, 0.85, 1.0]
            ),
            WidgetLabConfig(
                title: "DeepSeek",
                value: "随时为你解答",
                content: .title,
                size: .large,
                progress: 0.80,
                chartPoints: [0.5, 0.6, 0.4, 0.8, 0.7, 0.9, 0.6]
            )
        ]
    }

    // MARK: 增删改排序
    func addWidget() {
        let config = WidgetLabConfig(
            title: "新小组件",
            value: "128",
            content: .value,
            size: selectedSize,
            progress: 0.65,
            chartPoints: WidgetLabConfig.randomPoints()
        )
        configs.append(config)
        persist()
    }

    func deleteWidget(id: UUID) {
        configs.removeAll { $0.id == id }
        persist()
    }

    func moveWidget(from fromID: UUID, to toID: UUID) {
        guard let fromIndex = configs.firstIndex(where: { $0.id == fromID }),
              let toIndex = configs.firstIndex(where: { $0.id == toID }),
              fromIndex != toIndex else {
            return
        }
        let destination = toIndex > fromIndex ? toIndex + 1 : toIndex
        configs.move(fromOffsets: IndexSet(integer: fromIndex), toOffset: destination)
        persist()
    }

    func reset() {
        configs = WidgetLabCore.defaultConfigs()
        theme = .ocean
        selectedSize = .small
        islandState = .compact
        islandTitle = "正在播放"
        islandMessage = "DeepSeek · 深度思考中"
        persist()
    }

    /// 查找指定配置
    func config(withID id: UUID) -> WidgetLabConfig? {
        return configs.first { $0.id == id }
    }

    // MARK: 持久化
    private func makeSnapshot() -> WidgetLabSnapshot {
        return WidgetLabSnapshot(
            configs: configs,
            theme: theme,
            selectedSize: selectedSize,
            islandState: islandState,
            islandTitle: islandTitle,
            islandMessage: islandMessage
        )
    }

    func persist() {
        let snapshot = makeSnapshot()
        guard let data = try? JSONEncoder().encode(snapshot) else {
            return
        }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let snapshot = try? JSONDecoder().decode(WidgetLabSnapshot.self, from: data) else {
            configs = WidgetLabCore.defaultConfigs()
            return
        }
        configs = snapshot.configs
        theme = snapshot.theme
        selectedSize = snapshot.selectedSize
        islandState = snapshot.islandState
        islandTitle = snapshot.islandTitle
        islandMessage = snapshot.islandMessage
    }

    /// 导出当前配置为格式化 JSON 文本
    func exportJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(makeSnapshot()),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
