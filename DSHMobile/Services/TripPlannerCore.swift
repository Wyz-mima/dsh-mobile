import Foundation
import Combine

// MARK: - 格式化与通用工具（全部带 TripPlanner 前缀，避免全局命名冲突）

/// 行程模块专用格式化工具，纯 Foundation，不依赖 SwiftUI。
enum TripPlannerFormat {
    static let mediumDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    static let shortDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "M月d日"
        return formatter
    }()

    static func money(_ value: Double) -> String {
        String(format: "¥%.0f", value)
    }

    /// 把"从 0 点起的分钟数"格式化为 HH:mm，自动取模并防止负数。
    static func timeText(_ minute: Int) -> String {
        let normalized = ((minute % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", normalized / 60, normalized % 60)
    }

    static func durationText(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) 分钟" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) 小时" : "\(hours) 小时 \(rest) 分"
    }
}

// MARK: - 枚举（Codable + Identifiable，便于 Picker / ForEach 直接使用）

/// 活动类别：决定图标与预算分类汇总。
enum TripPlannerActivityCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case sight = "景点"
    case food = "美食"
    case transport = "交通"
    case hotel = "住宿"
    case shopping = "购物"
    case other = "其他"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .sight: return "camera"
        case .food: return "fork.knife"
        case .transport: return "tram"
        case .hotel: return "bed.double"
        case .shopping: return "bag"
        case .other: return "ellipsis.circle"
        }
    }
}

/// 打包清单分类。
enum TripPlannerPackingCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case document = "证件"
    case clothes = "衣物"
    case toiletry = "洗护"
    case electronic = "电子"
    case medicine = "药品"
    case other = "其他"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .document: return "doc.text"
        case .clothes: return "tshirt"
        case .toiletry: return "drop"
        case .electronic: return "bolt"
        case .medicine: return "cross.case"
        case .other: return "shippingbox"
        }
    }
}

/// 行程提示类型。
enum TripPlannerConflictKind: String, Codable, Hashable {
    case timeOverlap = "时间重叠"
    case tightConnection = "转场紧张"
    case longDay = "行程过满"
    case overBudget = "超出预算"

    var title: String { rawValue }

    var symbol: String {
        switch self {
        case .timeOverlap: return "clock.badge.exclamationmark"
        case .tightConnection: return "arrow.right.circle"
        case .longDay: return "figure.walk"
        case .overBudget: return "banknote"
        }
    }
}

// MARK: - 数据模型（Codable / Identifiable / Hashable）

/// 单个景点或活动条目：时间用"从 0 点起的分钟数"存储，避免 Date 时区干扰。
struct TripPlannerActivity: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var location: String
    var startMinute: Int
    var durationMinutes: Int
    var cost: Double
    var category: TripPlannerActivityCategory
    var note: String

    init(
        id: UUID = UUID(),
        title: String,
        location: String = "",
        startMinute: Int = 540,
        durationMinutes: Int = 60,
        cost: Double = 0,
        category: TripPlannerActivityCategory = .sight,
        note: String = ""
    ) {
        self.id = id
        self.title = title
        self.location = location
        self.startMinute = min(1439, max(0, startMinute))
        self.durationMinutes = min(1440, max(15, durationMinutes))
        self.cost = max(0, cost)
        self.category = category
        self.note = note
    }

    var startTimeText: String { TripPlannerFormat.timeText(startMinute) }
    var endTimeText: String { TripPlannerFormat.timeText(startMinute + durationMinutes) }
    var timeRangeText: String { "\(startTimeText) – \(endTimeText)" }
    var durationText: String { TripPlannerFormat.durationText(durationMinutes) }
    var costText: String { TripPlannerFormat.money(cost) }
    var noteText: String { note.isEmpty ? "无备注" : note }
    var locationText: String { location.isEmpty ? "地点待定" : location }
}

/// 一天的分区：主题 + 活动数组。
struct TripPlannerDay: Codable, Identifiable, Hashable {
    let id: UUID
    var dayIndex: Int
    var date: Date
    var theme: String
    var activities: [TripPlannerActivity]
    var note: String

    init(
        id: UUID = UUID(),
        dayIndex: Int,
        date: Date = Date(),
        theme: String = "",
        activities: [TripPlannerActivity] = [],
        note: String = ""
    ) {
        self.id = id
        self.dayIndex = dayIndex
        self.date = date
        self.theme = theme
        self.activities = activities
        self.note = note
    }

    /// 行程时间线：按开始时间升序排列。
    var sortedActivities: [TripPlannerActivity] {
        activities.sorted { $0.startMinute < $1.startMinute }
    }

    var themeText: String {
        let trimmed = theme.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "自由安排" : trimmed
    }

    var dateText: String { TripPlannerFormat.shortDate.string(from: date) }
    var activityCount: Int { activities.count }
    var totalCost: Double { activities.reduce(0) { $0 + $1.cost } }
    var totalDuration: Int { activities.reduce(0) { $0 + $1.durationMinutes } }
    var costText: String { TripPlannerFormat.money(totalCost) }
}

/// 打包清单条目。
struct TripPlannerPackingItem: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var category: TripPlannerPackingCategory
    var quantity: Int
    var isChecked: Bool

    init(
        id: UUID = UUID(),
        name: String,
        category: TripPlannerPackingCategory = .other,
        quantity: Int = 1,
        isChecked: Bool = false
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.quantity = min(99, max(1, quantity))
        self.isChecked = isChecked
    }

    var quantityText: String { "×\(quantity)" }
}

/// 一次完整的多日旅行行程：天分区 + 打包清单 + 预算一体化。
struct TripPlannerTrip: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var destination: String
    var startDate: Date
    var endDate: Date
    var budgetLimit: Double
    var days: [TripPlannerDay]
    var packing: [TripPlannerPackingItem]
    var note: String
    var isFavorite: Bool

    init(
        id: UUID = UUID(),
        title: String,
        destination: String = "",
        startDate: Date = Date(),
        endDate: Date = Date(),
        budgetLimit: Double = 5000,
        days: [TripPlannerDay] = [],
        packing: [TripPlannerPackingItem] = [],
        note: String = "",
        isFavorite: Bool = false
    ) {
        self.id = id
        self.title = title
        self.destination = destination
        self.startDate = startDate
        self.endDate = endDate >= startDate ? endDate : startDate
        self.budgetLimit = max(0, budgetLimit)
        self.days = days
        self.packing = packing
        self.note = note
        self.isFavorite = isFavorite
    }

    var dayCount: Int { days.count }
    var activityCount: Int { days.reduce(0) { $0 + $1.activityCount } }
    var totalCost: Double { days.reduce(0) { $0 + $1.totalCost } }
    var totalCostText: String { TripPlannerFormat.money(totalCost) }
    var packedCount: Int { packing.filter { $0.isChecked }.count }
    var packingTotal: Int { packing.count }
    var packingProgress: Double {
        packing.isEmpty ? 0 : Double(packedCount) / Double(packingTotal)
    }
    var dateRangeText: String {
        "\(TripPlannerFormat.shortDate.string(from: startDate)) – \(TripPlannerFormat.shortDate.string(from: endDate))"
    }
    var destinationText: String { destination.isEmpty ? "目的地待定" : destination }
    var remainingBudget: Double { budgetLimit - totalCost }
    var isOverBudget: Bool { budgetLimit > 0 && totalCost > budgetLimit }
    var favoriteSymbol: String { isFavorite ? "star.fill" : "star" }
}

/// 冲突提示条目：由核心层根据时间线与预算实时派生。
struct TripPlannerConflict: Codable, Identifiable, Hashable {
    let id: UUID
    var kind: TripPlannerConflictKind
    var dayID: UUID?
    var activityIDs: [UUID]
    var message: String

    init(
        id: UUID = UUID(),
        kind: TripPlannerConflictKind,
        dayID: UUID? = nil,
        activityIDs: [UUID] = [],
        message: String
    ) {
        self.id = id
        self.kind = kind
        self.dayID = dayID
        self.activityIDs = activityIDs
        self.message = message
    }

    var title: String { kind.title }
    var symbol: String { kind.symbol }
}

/// 分类预算汇总条目（用于预算页横向条形图）。
struct TripPlannerCategoryTotal: Codable, Identifiable, Hashable {
    var category: TripPlannerActivityCategory
    var amount: Double

    var id: String { category.rawValue }
    var amountText: String { TripPlannerFormat.money(amount) }
    var symbol: String { category.symbol }
}

// MARK: - 逻辑核心

/// 多日行程规划核心：管理多趟旅行、每日分区、活动条目、打包清单与预算，
/// 自动检测时间冲突并给出提示，全部通过 UserDefaults 纯本地持久化。
final class TripPlannerCore: ObservableObject {
    static let shared = TripPlannerCore()

    // MARK: @Published 状态

    @Published var trips: [TripPlannerTrip] = []
    @Published var activeTripID: UUID?
    @Published var conflicts: [TripPlannerConflict] = []
    @Published var statusMessage: String = "创建行程，开始规划多日旅行"

    // MARK: 本地存储

    private let defaults = UserDefaults.standard
    private enum StorageKey {
        static let trips = "TripPlanner_trips_v1"
        static let activeTripID = "TripPlanner_activeTripID_v1"
    }
    private let maxTrips = 40

    private init() {
        load()
    }

    // MARK: 派生属性

    var currentTrip: TripPlannerTrip? {
        trips.first { $0.id == activeTripID }
    }

    var hasTrip: Bool { currentTrip != nil }

    var daySections: [TripPlannerDay] {
        currentTrip?.days.sorted { $0.dayIndex < $1.dayIndex } ?? []
    }

    var activeDayCount: Int { currentTrip?.dayCount ?? 0 }
    var activeActivityCount: Int { currentTrip?.activityCount ?? 0 }
    var totalCostText: String { TripPlannerFormat.money(currentTrip?.totalCost ?? 0) }
    var budgetLimitText: String { TripPlannerFormat.money(currentTrip?.budgetLimit ?? 0) }
    var remainingText: String { TripPlannerFormat.money(currentTrip?.remainingBudget ?? 0) }
    var packingProgress: Double { currentTrip?.packingProgress ?? 0 }
    var packingProgressPercent: Int { Int((packingProgress * 100).rounded()) }
    var conflictCount: Int { conflicts.count }
    var isOverBudget: Bool { currentTrip?.isOverBudget ?? false }

    var expenseRatio: Double {
        guard let trip = currentTrip, trip.budgetLimit > 0 else { return 0 }
        return min(1, max(0, trip.totalCost / trip.budgetLimit))
    }

    var expensePercent: Int { Int((expenseRatio * 100).rounded()) }

    var averageDailyCost: Double {
        guard let trip = currentTrip, trip.dayCount > 0 else { return 0 }
        return trip.totalCost / Double(trip.dayCount)
    }

    // MARK: 持久化

    private func load() {
        if let data = defaults.data(forKey: StorageKey.trips),
           let decoded = try? JSONDecoder().decode([TripPlannerTrip].self, from: data) {
            trips = decoded
        }
        if let savedID = defaults.string(forKey: StorageKey.activeTripID),
           let uuid = UUID(uuidString: savedID) {
            activeTripID = uuid
        }
        if trips.isEmpty {
            loadSample()
        } else {
            if activeTripID == nil || !trips.contains(where: { $0.id == activeTripID }) {
                activeTripID = trips.first?.id
            }
            recomputeConflicts()
        }
    }

    private func persistTrips() {
        guard let data = try? JSONEncoder().encode(trips) else { return }
        defaults.set(data, forKey: StorageKey.trips)
        defaults.set(activeTripID?.uuidString, forKey: StorageKey.activeTripID)
    }

    /// 统一提交入口：持久化 + 重算冲突 + 可选状态提示。
    private func commit(_ message: String? = nil) {
        persistTrips()
        recomputeConflicts()
        if let message = message {
            statusMessage = message
        }
    }

    /// 对当前行程做原地修改（struct 数组元素修改即可触发 @Published）。
    private func mutateActive(_ transform: (inout TripPlannerTrip) -> Void) {
        guard let index = trips.firstIndex(where: { $0.id == activeTripID }) else { return }
        transform(&trips[index])
    }

    private func enforceTripLimit() {
        while trips.count > maxTrips {
            guard let lastID = trips.last?.id, lastID != activeTripID else { break }
            trips.removeLast()
        }
    }

    func announce(_ message: String) {
        statusMessage = message
    }

    // MARK: 冲突与时间线派生

    /// 检测同一天内活动重叠、转场紧张、行程过满，以及整趟行程超预算。
    private func recomputeConflicts() {
        guard let trip = currentTrip else {
            conflicts = []
            return
        }
        var result: [TripPlannerConflict] = []

        for day in trip.days {
            let sorted = day.sortedActivities
            if sorted.count >= 2 {
                for index in 0..<(sorted.count - 1) {
                    let first = sorted[index]
                    let second = sorted[index + 1]
                    let firstEnd = first.startMinute + first.durationMinutes
                    let gap = second.startMinute - firstEnd
                    if gap < 0 {
                        result.append(TripPlannerConflict(
                            kind: .timeOverlap,
                            dayID: day.id,
                            activityIDs: [first.id, second.id],
                            message: "第 \(day.dayIndex) 天「\(first.title)」与「\(second.title)」重叠 \(abs(gap)) 分钟"
                        ))
                    } else if gap < 15 {
                        result.append(TripPlannerConflict(
                            kind: .tightConnection,
                            dayID: day.id,
                            activityIDs: [first.id, second.id],
                            message: "第 \(day.dayIndex) 天「\(first.title)」到「\(second.title)」仅留 \(gap) 分钟转场"
                        ))
                    }
                }
            }
            if day.totalDuration > 12 * 60 {
                result.append(TripPlannerConflict(
                    kind: .longDay,
                    dayID: day.id,
                    activityIDs: [],
                    message: "第 \(day.dayIndex) 天活动合计 \(day.totalDuration / 60) 小时，注意体力分配"
                ))
            }
        }

        if trip.isOverBudget {
            result.append(TripPlannerConflict(
                kind: .overBudget,
                dayID: nil,
                activityIDs: [],
                message: "总花费超出预算 \(TripPlannerFormat.money(trip.totalCost - trip.budgetLimit))"
            ))
        }

        conflicts = result
    }

    /// 某天的行程时间线（按开始时间排序）。
    func timeline(for dayID: UUID) -> [TripPlannerActivity] {
        daySections.first { $0.id == dayID }?.sortedActivities ?? []
    }

    /// 按活动类别汇总花费，降序排列。
    func categoryTotals() -> [TripPlannerCategoryTotal] {
        var summary: [TripPlannerActivityCategory: Double] = [:]
        for day in daySections {
            for activity in day.activities {
                summary[activity.category, default: 0] += activity.cost
            }
        }
        return summary.map { TripPlannerCategoryTotal(category: $0.key, amount: $0.value) }
            .sorted { $0.amount > $1.amount }
    }

    func dayCostRatio(_ dayID: UUID) -> Double {
        guard let trip = currentTrip, trip.budgetLimit > 0,
              let day = trip.days.first(where: { $0.id == dayID }) else { return 0 }
        return min(1, max(0, day.totalCost / trip.budgetLimit))
    }

    func categoryRatio(_ amount: Double) -> Double {
        guard let trip = currentTrip, trip.totalCost > 0 else { return 0 }
        return min(1, max(0, amount / trip.totalCost))
    }

    // MARK: 行程 CRUD

    func createTrip(title: String, destination: String, startDate: Date, endDate: Date, budgetLimit: Double) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "行程名称不能为空"
            return
        }
        let validEnd = endDate >= startDate ? endDate : startDate
        var trip = TripPlannerTrip(
            title: trimmed,
            destination: destination.trimmingCharacters(in: .whitespacesAndNewlines),
            startDate: startDate,
            endDate: validEnd,
            budgetLimit: budgetLimit
        )
        let span = Calendar.current.dateComponents([.day], from: startDate, to: validEnd).day ?? 0
        let count = min(30, max(1, span + 1))
        var cursor = startDate
        for index in 0..<count {
            trip.days.append(TripPlannerDay(dayIndex: index + 1, date: cursor, theme: "", activities: [], note: ""))
            if let next = Calendar.current.date(byAdding: .day, value: 1, to: cursor) {
                cursor = next
            }
        }
        trips.insert(trip, at: 0)
        activeTripID = trip.id
        enforceTripLimit()
        commit("已创建「\(trimmed)」，共 \(count) 天")
    }

    func selectTrip(id: UUID) {
        guard trips.contains(where: { $0.id == id }) else { return }
        activeTripID = id
        commit("已切换到「\(currentTrip?.title ?? "行程")」")
    }

    func deleteTrip(id: UUID) {
        guard let index = trips.firstIndex(where: { $0.id == id }) else { return }
        let name = trips[index].title
        trips.remove(at: index)
        if activeTripID == id {
            activeTripID = trips.first?.id
        }
        commit("已删除行程「\(name)」")
    }

    func toggleTripFavorite(id: UUID) {
        guard let index = trips.firstIndex(where: { $0.id == id }) else { return }
        trips[index].isFavorite.toggle()
        commit(trips[index].isFavorite ? "已收藏行程" : "已取消收藏")
    }

    func updateTrip(id: UUID, title: String, destination: String, budgetLimit: Double, note: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "行程名称不能为空"
            return
        }
        guard let index = trips.firstIndex(where: { $0.id == id }) else { return }
        trips[index].title = trimmed
        trips[index].destination = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        trips[index].budgetLimit = max(0, budgetLimit)
        trips[index].note = note
        commit("行程信息已更新")
    }

    func setTripNote(_ note: String) {
        mutateActive { $0.note = note }
        commit("备注已保存")
    }

    // MARK: 每日分区 CRUD

    func addDay() {
        guard let trip = currentTrip else {
            statusMessage = "请先创建行程"
            return
        }
        let index = trip.dayCount + 1
        let baseDate = trip.days.last?.date ?? trip.startDate
        let date = Calendar.current.date(byAdding: .day, value: 1, to: baseDate) ?? baseDate
        mutateActive {
            $0.days.append(TripPlannerDay(dayIndex: index, date: date, theme: "", activities: [], note: ""))
        }
        commit("已添加第 \(index) 天")
    }

    func removeDay(id: UUID) {
        mutateActive { trip in
            guard let index = trip.days.firstIndex(where: { $0.id == id }) else { return }
            trip.days.remove(at: index)
            for dayIndex in trip.days.indices {
                trip.days[dayIndex].dayIndex = dayIndex + 1
            }
        }
        commit("已删除当天安排")
    }

    func setDayTheme(id: UUID, theme: String) {
        mutateActive { trip in
            guard let index = trip.days.firstIndex(where: { $0.id == id }) else { return }
            trip.days[index].theme = theme.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        commit("每日主题已更新")
    }

    // MARK: 活动条目 CRUD

    func addActivity(
        dayID: UUID,
        title: String,
        location: String,
        startMinute: Int,
        durationMinutes: Int,
        cost: Double,
        category: TripPlannerActivityCategory,
        note: String
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "活动名称不能为空"
            return
        }
        let activity = TripPlannerActivity(
            title: trimmed,
            location: location.trimmingCharacters(in: .whitespacesAndNewlines),
            startMinute: startMinute,
            durationMinutes: durationMinutes,
            cost: cost,
            category: category,
            note: note
        )
        mutateActive { trip in
            guard let index = trip.days.firstIndex(where: { $0.id == dayID }) else { return }
            trip.days[index].activities.append(activity)
        }
        commit("已添加活动「\(trimmed)」")
    }

    func updateActivity(
        dayID: UUID,
        id: UUID,
        title: String,
        location: String,
        startMinute: Int,
        durationMinutes: Int,
        cost: Double,
        category: TripPlannerActivityCategory,
        note: String
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "活动名称不能为空"
            return
        }
        let updated = TripPlannerActivity(
            id: id,
            title: trimmed,
            location: location.trimmingCharacters(in: .whitespacesAndNewlines),
            startMinute: startMinute,
            durationMinutes: durationMinutes,
            cost: cost,
            category: category,
            note: note
        )
        mutateActive { trip in
            guard let dayIndex = trip.days.firstIndex(where: { $0.id == dayID }) else { return }
            guard let activityIndex = trip.days[dayIndex].activities.firstIndex(where: { $0.id == id }) else { return }
            trip.days[dayIndex].activities[activityIndex] = updated
        }
        commit("活动已更新")
    }

    func removeActivity(dayID: UUID, id: UUID) {
        mutateActive { trip in
            guard let dayIndex = trip.days.firstIndex(where: { $0.id == dayID }) else { return }
            trip.days[dayIndex].activities.removeAll { $0.id == id }
        }
        commit("活动已删除")
    }

    // MARK: 打包清单

    func addPackingItem(name: String, category: TripPlannerPackingCategory, quantity: Int) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "物品名称不能为空"
            return
        }
        mutateActive {
            $0.packing.append(TripPlannerPackingItem(name: trimmed, category: category, quantity: quantity))
        }
        commit("已加入清单「\(trimmed)」")
    }

    func togglePackingItem(id: UUID) {
        mutateActive { trip in
            guard let index = trip.packing.firstIndex(where: { $0.id == id }) else { return }
            trip.packing[index].isChecked.toggle()
        }
        commit()
    }

    func setPackingQuantity(id: UUID, quantity: Int) {
        mutateActive { trip in
            guard let index = trip.packing.firstIndex(where: { $0.id == id }) else { return }
            trip.packing[index].quantity = min(99, max(1, quantity))
        }
        commit()
    }

    func removePackingItem(id: UUID) {
        mutateActive { $0.packing.removeAll { $0.id == id } }
        commit("物品已移除")
    }

    func clearCheckedPacking() {
        mutateActive { $0.packing.removeAll { $0.isChecked } }
        commit("已清除勾选物品")
    }

    /// 一键加入旅行必备清单，已存在的同名物品自动跳过。
    func applyPackingTemplate() {
        let presets: [(String, TripPlannerPackingCategory, Int)] = [
            ("身份证 / 护照", .document, 1),
            ("钱包与现金", .document, 1),
            ("换洗衣物", .clothes, 3),
            ("外套", .clothes, 1),
            ("洗漱包", .toiletry, 1),
            ("防晒霜", .toiletry, 1),
            ("充电器与充电宝", .electronic, 1),
            ("常用药品", .medicine, 1),
            ("雨具", .other, 1)
        ]
        var added = 0
        mutateActive { trip in
            for preset in presets {
                if !trip.packing.contains(where: { $0.name == preset.0 }) {
                    trip.packing.append(TripPlannerPackingItem(name: preset.0, category: preset.1, quantity: preset.2))
                    added += 1
                }
            }
        }
        commit("已加入 \(added) 项旅行必备清单")
    }

    // MARK: 行程卡片导出（纯文本，便于分享/复制）

    func exportCardText() -> String {
        guard let trip = currentTrip else { return "尚无行程可导出" }
        var lines: [String] = []
        lines.append("【行程卡片】\(trip.title)")
        lines.append("目的地：\(trip.destinationText)")
        lines.append("日期：\(trip.dateRangeText)　共 \(trip.dayCount) 天")
        lines.append("预算：\(TripPlannerFormat.money(trip.budgetLimit))　已花费：\(trip.totalCostText)")
        lines.append("打包进度：\(trip.packedCount)/\(trip.packingTotal) 项")
        lines.append("── 每日时间线 ──")
        for day in daySections {
            lines.append("第 \(day.dayIndex) 天 · \(day.dateText) · \(day.themeText)")
            if day.sortedActivities.isEmpty {
                lines.append("  （暂无活动）")
            } else {
                for activity in day.sortedActivities {
                    lines.append("  \(activity.timeRangeText) \(activity.title)｜\(activity.locationText)｜\(activity.costText)")
                }
            }
        }
        if !trip.note.isEmpty {
            lines.append("备注：\(trip.note)")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: 示例数据

    func loadSample() {
        let today = Date()
        let endDate = Calendar.current.date(byAdding: .day, value: 4, to: today) ?? today
        var trip = TripPlannerTrip(
            title: "京都赏枫 5 日游",
            destination: "日本 · 京都",
            startDate: today,
            endDate: endDate,
            budgetLimit: 12000,
            note: "红叶季出行，记得提前预订岚山小火车"
        )
        let themes = ["抵达与祇园", "岚山与金阁寺", "东山徒步", "伏见稻荷与购物", "返程"]
        for index in 0..<5 {
            let date = Calendar.current.date(byAdding: .day, value: index, to: today) ?? today
            var day = TripPlannerDay(dayIndex: index + 1, date: date, theme: themes[index])
            switch index {
            case 0:
                day.activities.append(TripPlannerActivity(title: "关西机场前往京都", location: "关西机场 → 京都站", startMinute: 540, durationMinutes: 150, cost: 280, category: .transport, note: "Haruka 特急"))
                day.activities.append(TripPlannerActivity(title: "祇园漫步", location: "祇园 · 花见小路", startMinute: 630, durationMinutes: 120, cost: 0, category: .sight, note: "傍晚灯笼很出片"))
                day.activities.append(TripPlannerActivity(title: "京都料理晚餐", location: "先斗町", startMinute: 1140, durationMinutes: 90, cost: 400, category: .food))
            case 1:
                day.activities.append(TripPlannerActivity(title: "岚山竹林", location: "岚山", startMinute: 480, durationMinutes: 120, cost: 0, category: .sight))
                day.activities.append(TripPlannerActivity(title: "岚山小火车", location: "嵯峨野", startMinute: 630, durationMinutes: 60, cost: 160, category: .transport))
                day.activities.append(TripPlannerActivity(title: "金阁寺", location: "金阁寺", startMinute: 840, durationMinutes: 90, cost: 60, category: .sight))
            case 2:
                day.activities.append(TripPlannerActivity(title: "清水寺", location: "东山", startMinute: 510, durationMinutes: 150, cost: 70, category: .sight))
                day.activities.append(TripPlannerActivity(title: "二年坂三年坂", location: "东山", startMinute: 675, durationMinutes: 90, cost: 0, category: .sight))
                day.activities.append(TripPlannerActivity(title: "抹茶甜品", location: "东山", startMinute: 795, durationMinutes: 60, cost: 120, category: .food))
            case 3:
                day.activities.append(TripPlannerActivity(title: "伏见稻荷大社", location: "伏见区", startMinute: 480, durationMinutes: 180, cost: 0, category: .sight))
                day.activities.append(TripPlannerActivity(title: "京都站商圈购物", location: "京都站", startMinute: 780, durationMinutes: 180, cost: 900, category: .shopping))
            case 4:
                day.activities.append(TripPlannerActivity(title: "酒店退房与前往机场", location: "京都站 → 关西机场", startMinute: 540, durationMinutes: 150, cost: 280, category: .transport))
            default:
                break
            }
            trip.days.append(day)
        }
        let presets: [(String, TripPlannerPackingCategory, Int)] = [
            ("护照与机票", .document, 1),
            ("换洗衣物", .clothes, 4),
            ("洗漱包", .toiletry, 1),
            ("充电器与充电宝", .electronic, 1),
            ("常用药品", .medicine, 1)
        ]
        for preset in presets {
            trip.packing.append(TripPlannerPackingItem(name: preset.0, category: preset.1, quantity: preset.2))
        }
        trips.insert(trip, at: 0)
        activeTripID = trip.id
        enforceTripLimit()
        commit("已载入示例行程「京都赏枫 5 日游」")
    }
}
