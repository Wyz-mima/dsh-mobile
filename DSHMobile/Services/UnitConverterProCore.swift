import Foundation

// MARK: - 单位定义与换算引擎

/// 单个单位的定义：以"倍率 + 偏移"描述与基准单位的关系。
/// - 换算到基准：base = (value + offset) * factor
/// - 从基准换算：value = base / factor - offset
/// offset 为 0 时即纯线性倍率换算；保留 offset 字段是为了让引擎具备
/// 处理"带零点平移"的换算能力（例如温标），避免与已有科学计算模块重复，
/// 本模块不启用温度类别。
struct UnitConverterProUnit: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let symbol: String
    let factor: Double
    let offset: Double

    init(id: String, name: String, symbol: String, factor: Double, offset: Double = 0) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.factor = factor
        self.offset = offset
    }

    /// 线性（可带偏移）换算：把 from 单位下的数值转换为 to 单位下的数值。
    static func convert(_ value: Double, from: UnitConverterProUnit, to: UnitConverterProUnit) -> Double {
        guard from.factor != 0, to.factor != 0 else { return value }
        let base = (value + from.offset) * from.factor
        return base / to.factor - to.offset
    }
}

// MARK: - 换算维度

/// 全维度换算分类。刻意避开科学计算模块已有的六类
/// （长度 / 重量 / 温度 / 面积 / 体积 / 时间），聚焦于开发者与数字生活场景。
enum UnitConverterProCategory: String, Codable, CaseIterable, Identifiable {
    case dataStorage
    case dataRate
    case speed
    case angle
    case pressure
    case energy
    case power
    case frequency
    case force
    case electricCharge

    var id: String { return rawValue }

    /// 中文分类名。
    var displayName: String {
        switch self {
        case .dataStorage: return "数据存储"
        case .dataRate: return "数据速率"
        case .speed: return "速度"
        case .angle: return "角度"
        case .pressure: return "压力"
        case .energy: return "能量"
        case .power: return "功率"
        case .frequency: return "频率"
        case .force: return "力"
        case .electricCharge: return "电量"
        }
    }

    /// 分类图标（SF Symbols）。
    var icon: String {
        switch self {
        case .dataStorage: return "internaldrive"
        case .dataRate: return "network"
        case .speed: return "speedometer"
        case .angle: return "angle"
        case .pressure: return "gauge"
        case .energy: return "battery.100.bolt"
        case .power: return "bolt.fill"
        case .frequency: return "waveform"
        case .force: return "arrow.left.and.right"
        case .electricCharge: return "battery.100"
        }
    }

    /// 分类说明（展示在输入框旁）。
    var summary: String {
        switch self {
        case .dataStorage: return "十进制 / 二进制存储单位"
        case .dataRate: return "带宽与传输速率"
        case .speed: return "陆地、航海与英制速度"
        case .angle: return "弧度、角度与圆周单位"
        case .pressure: return "压强常用单位"
        case .energy: return "功、热量与电能"
        case .power: return "功率与马力"
        case .frequency: return "赫兹与转速"
        case .force: return "牛顿与英制力"
        case .electricCharge: return "库仑与电池容量"
        }
    }

    /// 该类别下的全部目标单位。基准单位均为该类别第一个单位。
    var units: [UnitConverterProUnit] {
        switch self {
        case .dataStorage:
            // 基准：字节 B
            return [
                UnitConverterProUnit(id: "bit", name: "比特", symbol: "bit", factor: 1.0 / 8.0),
                UnitConverterProUnit(id: "byte", name: "字节", symbol: "B", factor: 1),
                UnitConverterProUnit(id: "kb", name: "千字节", symbol: "KB", factor: 1e3),
                UnitConverterProUnit(id: "mb", name: "兆字节", symbol: "MB", factor: 1e6),
                UnitConverterProUnit(id: "gb", name: "吉字节", symbol: "GB", factor: 1e9),
                UnitConverterProUnit(id: "tb", name: "太字节", symbol: "TB", factor: 1e12),
                UnitConverterProUnit(id: "kib", name: "二进制千字节", symbol: "KiB", factor: 1024),
                UnitConverterProUnit(id: "mib", name: "二进制兆字节", symbol: "MiB", factor: 1024 * 1024),
                UnitConverterProUnit(id: "gib", name: "二进制吉字节", symbol: "GiB", factor: 1024 * 1024 * 1024),
                UnitConverterProUnit(id: "tib", name: "二进制太字节", symbol: "TiB", factor: 1024 * 1024 * 1024 * 1024)
            ]
        case .dataRate:
            // 基准：比特每秒 bit/s
            return [
                UnitConverterProUnit(id: "bps", name: "比特每秒", symbol: "bps", factor: 1),
                UnitConverterProUnit(id: "kbps", name: "千比特每秒", symbol: "Kbps", factor: 1e3),
                UnitConverterProUnit(id: "mbps", name: "兆比特每秒", symbol: "Mbps", factor: 1e6),
                UnitConverterProUnit(id: "gbps", name: "吉比特每秒", symbol: "Gbps", factor: 1e9),
                UnitConverterProUnit(id: "tbps", name: "太比特每秒", symbol: "Tbps", factor: 1e12),
                UnitConverterProUnit(id: "Bps", name: "字节每秒", symbol: "B/s", factor: 8),
                UnitConverterProUnit(id: "KBps", name: "千字节每秒", symbol: "KB/s", factor: 8e3),
                UnitConverterProUnit(id: "MBps", name: "兆字节每秒", symbol: "MB/s", factor: 8e6),
                UnitConverterProUnit(id: "GBps", name: "吉字节每秒", symbol: "GB/s", factor: 8e9),
                UnitConverterProUnit(id: "KiBps", name: "二进制千字节每秒", symbol: "KiB/s", factor: 8192),
                UnitConverterProUnit(id: "MiBps", name: "二进制兆字节每秒", symbol: "MiB/s", factor: 8 * 1024 * 1024)
            ]
        case .speed:
            // 基准：米每秒 m/s
            return [
                UnitConverterProUnit(id: "mps", name: "米每秒", symbol: "m/s", factor: 1),
                UnitConverterProUnit(id: "kmh", name: "千米每小时", symbol: "km/h", factor: 1.0 / 3.6),
                UnitConverterProUnit(id: "mph", name: "英里每小时", symbol: "mph", factor: 0.44704),
                UnitConverterProUnit(id: "knot", name: "节", symbol: "kn", factor: 1852.0 / 3600.0),
                UnitConverterProUnit(id: "fps", name: "英尺每秒", symbol: "ft/s", factor: 0.3048)
            ]
        case .angle:
            // 基准：弧度 rad
            return [
                UnitConverterProUnit(id: "rad", name: "弧度", symbol: "rad", factor: 1),
                UnitConverterProUnit(id: "degree", name: "度", symbol: "°", factor: Double.pi / 180.0),
                UnitConverterProUnit(id: "grad", name: "百分度", symbol: "gon", factor: Double.pi / 200.0),
                UnitConverterProUnit(id: "arcmin", name: "角分", symbol: "′", factor: Double.pi / 10800.0),
                UnitConverterProUnit(id: "arcsec", name: "角秒", symbol: "″", factor: Double.pi / 648000.0),
                UnitConverterProUnit(id: "turn", name: "圈", symbol: "turn", factor: 2 * Double.pi)
            ]
        case .pressure:
            // 基准：帕斯卡 Pa
            return [
                UnitConverterProUnit(id: "pa", name: "帕斯卡", symbol: "Pa", factor: 1),
                UnitConverterProUnit(id: "kpa", name: "千帕", symbol: "kPa", factor: 1e3),
                UnitConverterProUnit(id: "mpa", name: "兆帕", symbol: "MPa", factor: 1e6),
                UnitConverterProUnit(id: "bar", name: "巴", symbol: "bar", factor: 1e5),
                UnitConverterProUnit(id: "mbar", name: "毫巴", symbol: "mbar", factor: 1e2),
                UnitConverterProUnit(id: "atm", name: "标准大气压", symbol: "atm", factor: 101325),
                UnitConverterProUnit(id: "psi", name: "磅力每平方英寸", symbol: "psi", factor: 6894.757293168),
                UnitConverterProUnit(id: "mmhg", name: "毫米汞柱", symbol: "mmHg", factor: 133.322387415),
                UnitConverterProUnit(id: "kgfcm2", name: "公斤力每平方厘米", symbol: "kgf/cm²", factor: 98066.5)
            ]
        case .energy:
            // 基准：焦耳 J
            return [
                UnitConverterProUnit(id: "j", name: "焦耳", symbol: "J", factor: 1),
                UnitConverterProUnit(id: "kj", name: "千焦", symbol: "kJ", factor: 1e3),
                UnitConverterProUnit(id: "mj", name: "兆焦", symbol: "MJ", factor: 1e6),
                UnitConverterProUnit(id: "cal", name: "卡路里", symbol: "cal", factor: 4.184),
                UnitConverterProUnit(id: "kcal", name: "千卡", symbol: "kcal", factor: 4184),
                UnitConverterProUnit(id: "wh", name: "瓦时", symbol: "Wh", factor: 3600),
                UnitConverterProUnit(id: "kwh", name: "千瓦时", symbol: "kWh", factor: 3.6e6),
                UnitConverterProUnit(id: "ev", name: "电子伏特", symbol: "eV", factor: 1.602176634e-19),
                UnitConverterProUnit(id: "btu", name: "英热单位", symbol: "BTU", factor: 1055.05585262)
            ]
        case .power:
            // 基准：瓦特 W
            return [
                UnitConverterProUnit(id: "w", name: "瓦特", symbol: "W", factor: 1),
                UnitConverterProUnit(id: "kw", name: "千瓦", symbol: "kW", factor: 1e3),
                UnitConverterProUnit(id: "mw", name: "兆瓦", symbol: "MW", factor: 1e6),
                UnitConverterProUnit(id: "hpm", name: "公制马力", symbol: "PS", factor: 735.49875),
                UnitConverterProUnit(id: "hpi", name: "英制马力", symbol: "hp", factor: 745.699871582),
                UnitConverterProUnit(id: "btuh", name: "英热单位每小时", symbol: "BTU/h", factor: 0.29307107),
                UnitConverterProUnit(id: "cals", name: "卡每秒", symbol: "cal/s", factor: 4.184)
            ]
        case .frequency:
            // 基准：赫兹 Hz
            return [
                UnitConverterProUnit(id: "hz", name: "赫兹", symbol: "Hz", factor: 1),
                UnitConverterProUnit(id: "khz", name: "千赫", symbol: "kHz", factor: 1e3),
                UnitConverterProUnit(id: "mhz", name: "兆赫", symbol: "MHz", factor: 1e6),
                UnitConverterProUnit(id: "ghz", name: "吉赫", symbol: "GHz", factor: 1e9),
                UnitConverterProUnit(id: "thz", name: "太赫", symbol: "THz", factor: 1e12),
                UnitConverterProUnit(id: "rpm", name: "转每分钟", symbol: "rpm", factor: 1.0 / 60.0)
            ]
        case .force:
            // 基准：牛顿 N
            return [
                UnitConverterProUnit(id: "n", name: "牛顿", symbol: "N", factor: 1),
                UnitConverterProUnit(id: "kn_f", name: "千牛", symbol: "kN", factor: 1e3),
                UnitConverterProUnit(id: "mn_f", name: "兆牛", symbol: "MN", factor: 1e6),
                UnitConverterProUnit(id: "dyn", name: "达因", symbol: "dyn", factor: 1e-5),
                UnitConverterProUnit(id: "kgf", name: "公斤力", symbol: "kgf", factor: 9.80665),
                UnitConverterProUnit(id: "lbf", name: "磅力", symbol: "lbf", factor: 4.4482216152605)
            ]
        case .electricCharge:
            // 基准：库仑 C
            return [
                UnitConverterProUnit(id: "c", name: "库仑", symbol: "C", factor: 1),
                UnitConverterProUnit(id: "mah", name: "毫安时", symbol: "mAh", factor: 3.6),
                UnitConverterProUnit(id: "ah", name: "安时", symbol: "Ah", factor: 3600),
                UnitConverterProUnit(id: "kah", name: "千安时", symbol: "kAh", factor: 3.6e6),
                UnitConverterProUnit(id: "e_charge", name: "元电荷", symbol: "e", factor: 1.602176634e-19)
            ]
        }
    }

    /// 默认源单位。
    var defaultFromID: String {
        if let first = units.first { return first.id }
        return ""
    }
}

// MARK: - 换算结果 / 快捷对 / 历史 / 自定义规则

/// 单个目标单位的换算结果。
struct UnitConverterProResult: Identifiable, Hashable {
    let id: String
    let unit: UnitConverterProUnit
    let value: Double
    let displayText: String
}

/// 常用换算快捷对（跨单位直接给出结果）。
struct UnitConverterProQuickPair: Codable, Hashable, Identifiable {
    let id: String
    let categoryRaw: String
    let fromID: String
    let toID: String
    let title: String

    init(id: String, categoryRaw: String, fromID: String, toID: String, title: String) {
        self.id = id
        self.categoryRaw = categoryRaw
        self.fromID = fromID
        self.toID = toID
        self.title = title
    }

    /// 所属分类，遇到未知原始值回退到数据存储。
    var category: UnitConverterProCategory {
        return UnitConverterProCategory(rawValue: categoryRaw) ?? .dataStorage
    }
}

/// 历史记录条目。只保存换算表达式文本，不保存任何敏感原文。
struct UnitConverterProHistoryItem: Codable, Hashable, Identifiable {
    let id: UUID
    let date: Date
    let categoryRaw: String
    let expression: String
    let resultText: String

    init(id: UUID = UUID(),
         date: Date = Date(),
         categoryRaw: String,
         expression: String,
         resultText: String) {
        self.id = id
        self.date = date
        self.categoryRaw = categoryRaw
        self.expression = expression
        self.resultText = resultText
    }

    /// 简短时间文案。
    var timeText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

/// 用户自定义线性单位对：1 A = factor B。
struct UnitConverterProCustomRule: Codable, Hashable, Identifiable {
    let id: UUID
    let name: String
    let fromName: String
    let toName: String
    let factor: Double
    let createdAt: Date

    init(id: UUID = UUID(),
         name: String,
         fromName: String,
         toName: String,
         factor: Double,
         createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.fromName = fromName
        self.toName = toName
        self.factor = factor
        self.createdAt = createdAt
    }

    /// 规则描述文案。
    var expression: String {
        return "1 \(fromName) = \(UnitConverterProCore.format(factor)) \(toName)"
    }
}

/// 写入 UserDefaults 的完整数据。
struct UnitConverterProStore: Codable {
    var history: [UnitConverterProHistoryItem] = []
    var customRules: [UnitConverterProCustomRule] = []
    var favoritePairIDs: [String] = []
}

// MARK: - 状态管理

/// 全能单位换算核心：全维度实时换算、快捷对、历史记录与自定义线性单位。
class UnitConverterProCore: ObservableObject {
    /// 当前查看的换算类别。
    @Published var selectedCategory: UnitConverterProCategory = .dataStorage
    /// 输入框中的原始数值文本。
    @Published var inputText: String = "1"
    /// 当前源单位标识。
    @Published var fromUnitID: String = UnitConverterProCategory.dataStorage.defaultFromID
    /// 持久化数据（只读对外）。
    @Published private(set) var store: UnitConverterProStore = UnitConverterProStore()

    private let storageKey = "UnitConverterPro.Store.v1"
    private let historyLimit = 40

    /// 内置常用快捷对。
    static let presetQuickPairs: [UnitConverterProQuickPair] = [
        UnitConverterProQuickPair(id: "gb-gib", categoryRaw: "dataStorage", fromID: "gb", toID: "gib", title: "GB → GiB"),
        UnitConverterProQuickPair(id: "tb-tib", categoryRaw: "dataStorage", fromID: "tb", toID: "tib", title: "TB → TiB"),
        UnitConverterProQuickPair(id: "mib-mb", categoryRaw: "dataStorage", fromID: "mib", toID: "mb", title: "MiB → MB"),
        UnitConverterProQuickPair(id: "mbps-mBps", categoryRaw: "dataRate", fromID: "mbps", toID: "MBps", title: "Mbps → MB/s"),
        UnitConverterProQuickPair(id: "kmh-mph", categoryRaw: "speed", fromID: "kmh", toID: "mph", title: "km/h → mph"),
        UnitConverterProQuickPair(id: "knot-kmh", categoryRaw: "speed", fromID: "knot", toID: "kmh", title: "节 → km/h"),
        UnitConverterProQuickPair(id: "degree-rad", categoryRaw: "angle", fromID: "degree", toID: "rad", title: "° → rad"),
        UnitConverterProQuickPair(id: "psi-bar", categoryRaw: "pressure", fromID: "psi", toID: "bar", title: "psi → bar"),
        UnitConverterProQuickPair(id: "kwh-j", categoryRaw: "energy", fromID: "kwh", toID: "j", title: "kWh → J"),
        UnitConverterProQuickPair(id: "kcal-kj", categoryRaw: "energy", fromID: "kcal", toID: "kj", title: "kcal → kJ"),
        UnitConverterProQuickPair(id: "hp-kw", categoryRaw: "power", fromID: "hpi", toID: "kw", title: "hp → kW"),
        UnitConverterProQuickPair(id: "rpm-hz", categoryRaw: "frequency", fromID: "rpm", toID: "hz", title: "rpm → Hz"),
        UnitConverterProQuickPair(id: "kgf-n", categoryRaw: "force", fromID: "kgf", toID: "n", title: "kgf → N"),
        UnitConverterProQuickPair(id: "mah-c", categoryRaw: "electricCharge", fromID: "mah", toID: "c", title: "mAh → C")
    ]

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(UnitConverterProStore.self, from: data) {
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

    // MARK: 输入与选择

    /// 当前类别下的全部单位。
    var currentUnits: [UnitConverterProUnit] {
        return selectedCategory.units
    }

    /// 当前源单位（若标识失效则回退到第一个单位）。
    var fromUnit: UnitConverterProUnit {
        if let unit = currentUnits.first(where: { $0.id == fromUnitID }) {
            return unit
        }
        return currentUnits[0]
    }

    /// 解析后的输入数值；输入非法时按 0 处理，保证界面永不崩溃。
    var inputValue: Double {
        let cleaned = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(cleaned) ?? 0
    }

    /// 切换类别，并把源单位重置为该类别的默认单位。
    func selectCategory(_ category: UnitConverterProCategory) {
        selectedCategory = category
        fromUnitID = category.defaultFromID
    }

    /// 选择源单位。
    func selectFromUnit(id: String) {
        if currentUnits.contains(where: { $0.id == id }) {
            fromUnitID = id
        }
    }

    // MARK: 换算

    /// 计算当前输入在该类别下所有目标单位的结果。
    func results() -> [UnitConverterProResult] {
        let value = inputValue
        let source = fromUnit
        return currentUnits.map { unit in
            let converted = UnitConverterProUnit.convert(value, from: source, to: unit)
            return UnitConverterProResult(id: unit.id,
                                          unit: unit,
                                          value: converted,
                                          displayText: UnitConverterProCore.format(converted))
        }
    }

    /// 在指定类别下把数值从 fromID 换算为 toID。
    func convert(_ value: Double,
                 category: UnitConverterProCategory,
                 fromID: String,
                 toID: String) -> Double? {
        guard let source = category.units.first(where: { $0.id == fromID }),
              let target = category.units.first(where: { $0.id == toID }) else {
            return nil
        }
        return UnitConverterProUnit.convert(value, from: source, to: target)
    }

    /// 通用的数值展示：大数与极小值使用科学计数法，其余去掉末尾无意义的 0。
    static func format(_ value: Double) -> String {
        if !value.isFinite { return "—" }
        if value == 0 { return "0" }
        let magnitude = Swift.abs(value)
        if magnitude >= 1_000_000 || magnitude < 0.0001 {
            return String(format: "%.4e", value)
        }
        var text = String(format: "%.6f", value)
        while text.hasSuffix("0") {
            text.removeLast()
        }
        if text.hasSuffix(".") {
            text.removeLast()
        }
        return text
    }

    // MARK: 历史记录

    /// 记录一条换算历史。
    func recordHistory(value: Double,
                       categoryRaw: String,
                       fromSymbol: String,
                       toSymbol: String,
                       result: Double) {
        let item = UnitConverterProHistoryItem(categoryRaw: categoryRaw,
                                               expression: "\(Self.format(value)) \(fromSymbol) = \(Self.format(result)) \(toSymbol)",
                                               resultText: Self.format(result))
        store.history.insert(item, at: 0)
        if store.history.count > historyLimit {
            store.history = Array(store.history.prefix(historyLimit))
        }
        save()
    }

    /// 记录当前源单位到某个目标单位的换算结果。
    func recordHistory(toUnitID: String) {
        guard let target = currentUnits.first(where: { $0.id == toUnitID }) else { return }
        let result = UnitConverterProUnit.convert(inputValue, from: fromUnit, to: target)
        recordHistory(value: inputValue,
                      categoryRaw: selectedCategory.rawValue,
                      fromSymbol: fromUnit.symbol,
                      toSymbol: target.symbol,
                      result: result)
    }

    /// 记录一次快捷对换算。
    func recordQuickPair(_ pair: UnitConverterProQuickPair) {
        let category = pair.category
        guard let value = convert(inputValue, category: category, fromID: pair.fromID, toID: pair.toID),
              let source = category.units.first(where: { $0.id == pair.fromID }),
              let target = category.units.first(where: { $0.id == pair.toID }) else {
            return
        }
        recordHistory(value: inputValue,
                      categoryRaw: pair.categoryRaw,
                      fromSymbol: source.symbol,
                      toSymbol: target.symbol,
                      result: value)
    }

    /// 删除单条历史记录。
    func deleteHistory(id: UUID) {
        store.history.removeAll { $0.id == id }
        save()
    }

    /// 清空全部历史记录。
    func clearHistory() {
        store.history.removeAll()
        save()
    }

    // MARK: 快捷对收藏

    /// 判断快捷对是否已收藏。
    func isFavorite(_ pairID: String) -> Bool {
        return store.favoritePairIDs.contains(pairID)
    }

    /// 切换快捷对收藏状态。
    func toggleFavorite(_ pairID: String) {
        if let index = store.favoritePairIDs.firstIndex(of: pairID) {
            store.favoritePairIDs.remove(at: index)
        } else {
            store.favoritePairIDs.append(pairID)
        }
        save()
    }

    // MARK: 自定义单位

    /// 新增自定义线性单位对；失败时返回错误文案，成功返回 nil。
    func addCustomRule(name: String, fromName: String, toName: String, factor: Double) -> String? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanFrom = fromName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTo = toName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty && !cleanFrom.isEmpty && !cleanTo.isEmpty else {
            return "请填写规则名称与两个单位名称"
        }
        guard cleanFrom != cleanTo else {
            return "两个单位名称不能相同"
        }
        guard factor.isFinite && factor > 0 else {
            return "换算系数必须为正数"
        }
        let rule = UnitConverterProCustomRule(name: cleanName,
                                              fromName: cleanFrom,
                                              toName: cleanTo,
                                              factor: factor)
        store.customRules.append(rule)
        save()
        return nil
    }

    /// 删除自定义单位对。
    func deleteCustomRule(id: UUID) {
        store.customRules.removeAll { $0.id == id }
        save()
    }

    /// 自定义单位换算：forward 为 true 表示 A → B，否则为 B → A。
    func convertCustom(_ value: Double, rule: UnitConverterProCustomRule, forward: Bool) -> Double {
        if forward {
            return value * rule.factor
        }
        guard rule.factor != 0 else { return value }
        return value / rule.factor
    }
}
