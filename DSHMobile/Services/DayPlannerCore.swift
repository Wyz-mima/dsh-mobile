import Foundation
import SwiftUI

// MARK: - 时间工具

/// 一天的时间轴范围与换算工具（7:00 - 23:00），全部以"距零点的分钟数"表示。
enum DayPlannerTime {
    /// 时间轴起始小时。
    static let startHour = 7
    /// 时间轴结束小时（不含该整点的网格线绘制）。
    static let endHour = 23
    /// 时间轴覆盖的小时数。
    static let hoursCount = endHour - startHour
    /// 所有需要绘制网格线的小时。
    static let allHours = Array(startHour..<endHour)

    /// 时间轴起始分钟数（7:00）。
    static let dayStartMinutes = startHour * 60
    /// 时间轴结束分钟数（23:00）。
    static let dayEndMinutes = endHour * 60

    /// 把分钟数格式化为 HH:mm。
    static func format(minutes: Int) -> String {
        let hour = minutes / 60
        let minute = minutes % 60
        return String(format: "%02d:%02d", hour, minute)
    }

    /// 将分钟数限制在时间轴范围内。
    static func clamp(_ minutes: Int) -> Int {
        return max(dayStartMinutes, min(dayEndMinutes, minutes))
    }

    /// 按给定步长对齐分钟数（默认 15 分钟），并限制在时间轴范围内。
    static func snap(_ minutes: Int, step: Int = 15) -> Int {
        let safeStep = max(1, step)
        let snapped = Int(round(Double(minutes) / Double(safeStep))) * safeStep
        return clamp(snapped)
    }

    /// 计算合法的开始时间：保证"开始 + 时长"不超出时间轴。
    static func clampedStart(_ start: Int, duration: Int) -> Int {
        let safeDuration = max(15, duration)
        return max(dayStartMinutes, min(start, dayEndMinutes - safeDuration))
    }
}

// MARK: - 数据模型

/// 时间块分类：以整数原始值存储，颜色以十六进制字符串保存，避免 Color 参与编解码。
enum DayPlannerCategory: Int, Codable, CaseIterable, Identifiable, Hashable {
    case work = 0
    case study = 1
    case life = 2
    case health = 3
    case rest = 4

    var id: Int { return rawValue }

    /// 中文分类名。
    var displayName: String {
        switch self {
        case .work: return "工作"
        case .study: return "学习"
        case .life: return "生活"
        case .health: return "健康"
        case .rest: return "休息"
        }
    }

    /// 分类对应的十六进制颜色。
    var colorHex: String {
        switch self {
        case .work: return "#4F7CFF"
        case .study: return "#9B59FF"
        case .life: return "#FF9F43"
        case .health: return "#2ED47A"
        case .rest: return "#8E9AAF"
        }
    }
}

/// 单个时间块。
struct DayPlannerBlock: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    /// 开始时间（距零点的分钟数）。
    var startMinutes: Int
    /// 持续时长（分钟）。
    var durationMinutes: Int
    var category: DayPlannerCategory
    var isCompleted: Bool
    var note: String

    init(id: UUID = UUID(),
         title: String = "",
         startMinutes: Int = 9 * 60,
         durationMinutes: Int = 60,
         category: DayPlannerCategory = .work,
         isCompleted: Bool = false,
         note: String = "") {
        self.id = id
        self.title = title
        self.startMinutes = startMinutes
        self.durationMinutes = durationMinutes
        self.category = category
        self.isCompleted = isCompleted
        self.note = note
    }

    /// 结束时间（距零点的分钟数）。
    var endMinutes: Int {
        return startMinutes + durationMinutes
    }

    /// 时间范围文案，如 "09:00–10:30"。
    var timeRangeText: String {
        return DayPlannerTime.format(minutes: startMinutes) + "–" + DayPlannerTime.format(minutes: endMinutes)
    }

    /// 时长文案。
    var durationText: String {
        if durationMinutes < 60 {
            return "\(durationMinutes) 分钟"
        }
        let hour = durationMinutes / 60
        let minute = durationMinutes % 60
        return minute == 0 ? "\(hour) 小时" : "\(hour) 小时 \(minute) 分"
    }

    /// 判断与另一个时间块是否存在时间重叠（半开区间）。
    func conflicts(with other: DayPlannerBlock) -> Bool {
        return self.startMinutes < other.endMinutes && other.startMinutes < self.endMinutes
    }
}

/// 某一天的完成度统计。
struct DayPlannerStats {
    var total: Int
    var completed: Int
    var progress: Double
    var totalMinutes: Int
    var completedMinutes: Int
}

/// 可快速套用的时间块模板。
struct DayPlannerTemplate: Identifiable {
    let id: String
    let name: String
    let summary: String
    let blocks: [DayPlannerBlock]

    /// 内置模板列表。
    static let presets: [DayPlannerTemplate] = [
        DayPlannerTemplate(
            id: "efficient-workday",
            name: "高效工作日",
            summary: "围绕核心项目安排深度工作与复盘",
            blocks: [
                DayPlannerBlock(title: "核心项目开发", startMinutes: 9 * 60, durationMinutes: 90, category: .work),
                DayPlannerBlock(title: "邮件与沟通", startMinutes: 10 * 60 + 45, durationMinutes: 45, category: .work),
                DayPlannerBlock(title: "午餐与散步", startMinutes: 12 * 60, durationMinutes: 60, category: .life),
                DayPlannerBlock(title: "深度专注时段", startMinutes: 14 * 60, durationMinutes: 90, category: .work),
                DayPlannerBlock(title: "学习提升", startMinutes: 16 * 60, durationMinutes: 60, category: .study),
                DayPlannerBlock(title: "健身运动", startMinutes: 19 * 60 + 30, durationMinutes: 60, category: .health)
            ]
        ),
        DayPlannerTemplate(
            id: "study-day",
            name: "学习型一天",
            summary: "阅读、课程、练习与复盘层层递进",
            blocks: [
                DayPlannerBlock(title: "晨间阅读", startMinutes: 8 * 60 + 30, durationMinutes: 90, category: .study),
                DayPlannerBlock(title: "课程学习", startMinutes: 10 * 60 + 30, durationMinutes: 90, category: .study),
                DayPlannerBlock(title: "午休", startMinutes: 12 * 60 + 30, durationMinutes: 60, category: .rest),
                DayPlannerBlock(title: "实践练习", startMinutes: 14 * 60, durationMinutes: 90, category: .study),
                DayPlannerBlock(title: "复盘笔记", startMinutes: 16 * 60, durationMinutes: 60, category: .study),
                DayPlannerBlock(title: "轻松娱乐", startMinutes: 20 * 60, durationMinutes: 60, category: .rest)
            ]
        ),
        DayPlannerTemplate(
            id: "relaxed-weekend",
            name: "轻松周末",
            summary: "慢节奏安排，留出兴趣与社交时间",
            blocks: [
                DayPlannerBlock(title: "悠闲早餐", startMinutes: 9 * 60, durationMinutes: 60, category: .life),
                DayPlannerBlock(title: "户外散步", startMinutes: 10 * 60 + 30, durationMinutes: 90, category: .health),
                DayPlannerBlock(title: "兴趣时间", startMinutes: 14 * 60, durationMinutes: 120, category: .rest),
                DayPlannerBlock(title: "朋友聚餐", startMinutes: 19 * 60, durationMinutes: 90, category: .life)
            ]
        ),
        DayPlannerTemplate(
            id: "fitness-day",
            name: "健身日",
            summary: "晨跑、力量与有氧搭配合理饮食",
            blocks: [
                DayPlannerBlock(title: "晨跑", startMinutes: 8 * 60, durationMinutes: 60, category: .health),
                DayPlannerBlock(title: "力量训练", startMinutes: 10 * 60, durationMinutes: 60, category: .health),
                DayPlannerBlock(title: "营养午餐", startMinutes: 13 * 60, durationMinutes: 60, category: .life),
                DayPlannerBlock(title: "有氧运动", startMinutes: 17 * 60, durationMinutes: 90, category: .health),
                DayPlannerBlock(title: "拉伸放松", startMinutes: 21 * 60, durationMinutes: 60, category: .health)
            ]
        )
    ]
}

/// 写入 UserDefaults 的完整数据。
struct DayPlannerStore: Codable {
    /// key 为 "yyyy-MM-dd"，value 为当天的时间块。
    var days: [String: [DayPlannerBlock]] = [:]
}

// MARK: - 状态管理

/// 时间块规划器核心：按日期管理时间块、冲突检测、完成度统计、模板套用与本地持久化。
class DayPlannerCore: ObservableObject {
    /// 当前查看的日期。
    @Published var selectedDate: Date = Date()
    /// 全部日期的计划数据（只读对外）。
    @Published private(set) var store: DayPlannerStore = DayPlannerStore()

    private let storageKey = "DayPlanner.Store.v1"
    private let calendar = Calendar.current

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(DayPlannerStore.self, from: data) {
            self.store = decoded
        }
    }

    // MARK: 本地持久化

    /// 将当前数据写入 UserDefaults。
    func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // MARK: 日期

    /// 生成某一天的日期键。
    private func dateKey(for date: Date) -> String {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// 当前日期的中文标题。
    func selectedDateTitle() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium
        return formatter.string(from: selectedDate)
    }

    /// 判断给定日期是否为今天。
    func isToday(_ date: Date) -> Bool {
        return calendar.isDateInToday(date)
    }

    /// 按天数前后移动当前日期。
    func moveDay(by days: Int) {
        if let newDate = calendar.date(byAdding: .day, value: days, to: selectedDate) {
            selectedDate = newDate
        }
    }

    /// 回到今天。
    func goToToday() {
        selectedDate = Date()
    }

    // MARK: 查询

    /// 当前日期的时间块（按开始时间升序）。
    var currentBlocks: [DayPlannerBlock] {
        let key = dateKey(for: selectedDate)
        let blocks = store.days[key] ?? []
        return blocks.sorted { $0.startMinutes < $1.startMinutes }
    }

    /// 指定日期的时间块。
    func blocks(for date: Date) -> [DayPlannerBlock] {
        let key = dateKey(for: date)
        return (store.days[key] ?? []).sorted { $0.startMinutes < $1.startMinutes }
    }

    /// 存在时间冲突的时间块标识集合。
    func conflictingBlockIDs() -> Set<UUID> {
        var result = Set<UUID>()
        let blocks = currentBlocks
        for i in blocks.indices {
            for j in blocks.indices where j > i {
                if blocks[i].conflicts(with: blocks[j]) {
                    result.insert(blocks[i].id)
                    result.insert(blocks[j].id)
                }
            }
        }
        return result
    }

    /// 当前日期的完成度统计。
    func stats() -> DayPlannerStats {
        let blocks = currentBlocks
        let total = blocks.count
        let completed = blocks.filter { $0.isCompleted }.count
        let progress = total == 0 ? 0 : Double(completed) / Double(total)
        let totalMinutes = blocks.reduce(0) { $0 + $1.durationMinutes }
        let completedMinutes = blocks.filter { $0.isCompleted }.reduce(0) { $0 + $1.durationMinutes }
        return DayPlannerStats(total: total,
                               completed: completed,
                               progress: progress,
                               totalMinutes: totalMinutes,
                               completedMinutes: completedMinutes)
    }

    // MARK: 增删改

    /// 修改当前日期的时间块数组并持久化。
    private func updateCurrentBlocks(_ change: (inout [DayPlannerBlock]) -> Void) {
        let key = dateKey(for: selectedDate)
        var blocks = store.days[key] ?? []
        change(&blocks)
        store.days[key] = blocks
        save()
    }

    /// 新增时间块。
    func addBlock(title: String,
                  startMinutes: Int,
                  durationMinutes: Int,
                  category: DayPlannerCategory,
                  note: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let block = DayPlannerBlock(title: cleanTitle,
                                    startMinutes: DayPlannerTime.clampedStart(startMinutes, duration: durationMinutes),
                                    durationMinutes: max(15, durationMinutes),
                                    category: category,
                                    note: note)
        updateCurrentBlocks { $0.append(block) }
    }

    /// 编辑指定时间块。
    func updateBlock(id: UUID,
                     title: String,
                     startMinutes: Int,
                     durationMinutes: Int,
                     category: DayPlannerCategory,
                     note: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        updateCurrentBlocks { blocks in
            if let index = blocks.firstIndex(where: { $0.id == id }) {
                blocks[index].title = cleanTitle
                blocks[index].durationMinutes = max(15, durationMinutes)
                blocks[index].startMinutes = DayPlannerTime.clampedStart(startMinutes,
                                                                          duration: blocks[index].durationMinutes)
                blocks[index].category = category
                blocks[index].note = note
            }
        }
    }

    /// 删除指定时间块。
    func deleteBlock(id: UUID) {
        updateCurrentBlocks { $0.removeAll { $0.id == id } }
    }

    /// 切换时间块的完成状态。
    func toggleCompletion(id: UUID) {
        updateCurrentBlocks { blocks in
            if let index = blocks.firstIndex(where: { $0.id == id }) {
                blocks[index].isCompleted.toggle()
            }
        }
    }

    /// 移动时间块到新的开始时间（用于拖动或按钮微调）。
    func moveBlock(id: UUID, toStartMinutes start: Int) {
        updateCurrentBlocks { blocks in
            if let index = blocks.firstIndex(where: { $0.id == id }) {
                blocks[index].startMinutes = DayPlannerTime.clampedStart(start,
                                                                          duration: blocks[index].durationMinutes)
            }
        }
    }

    // MARK: 模板

    /// 套用模板：替换当前日期的全部时间块，并重置完成状态。
    func applyTemplate(id: String) {
        guard let template = DayPlannerTemplate.presets.first(where: { $0.id == id }) else { return }
        let fresh = template.blocks.map { block in
            return DayPlannerBlock(title: block.title,
                                   startMinutes: block.startMinutes,
                                   durationMinutes: block.durationMinutes,
                                   category: block.category,
                                   isCompleted: false,
                                   note: block.note)
        }
        updateCurrentBlocks { $0 = fresh }
    }

    /// 清空当前日期的全部时间块。
    func clearCurrentDay() {
        updateCurrentBlocks { $0.removeAll() }
    }
}
