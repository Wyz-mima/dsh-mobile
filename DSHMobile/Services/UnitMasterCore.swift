import Foundation

// MARK: - 科学单位换算大师 UnitMasterCore
//
// 模块前缀统一为 UnitMaster，避免与工程内已有的「全能单位换算 / 汇率换算 / 科学计算」
// 重名。本模块定位是「更全物理单位 + 自定义换算公式 + 批量换算表 + 历史」：
//   · 11 大类物理单位（长度/质量/时间/温度/面积/体积/速度/压力/能量/功率/数据存储）
//   · 仿射换算模型 base = value * factor + offset，精确支持温度等非比例单位
//   · 自定义公式（x 表达式，支持 + - * / ^、括号、pi/e 常量）收藏与求值
//   · 批量换算表（单个基准值换算到全部单位 / 多值换算到指定目标）
//   · 换算历史、快捷入口、搜索筛选、统计
//
// 纯 Foundation，无网络、无第三方依赖，可完全离线工作。
// 类不标注主线程隔离特性，便于视图以 @StateObject ... = UnitMasterCore.shared 引用。

// MARK: - 类别

enum UnitMasterCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case length
    case mass
    case time
    case temperature
    case area
    case volume
    case speed
    case pressure
    case energy
    case power
    case dataStorage

    var id: String { rawValue }

    var label: String {
        switch self {
        case .length: return "长度"
        case .mass: return "质量"
        case .time: return "时间"
        case .temperature: return "温度"
        case .area: return "面积"
        case .volume: return "体积"
        case .speed: return "速度"
        case .pressure: return "压力"
        case .energy: return "能量"
        case .power: return "功率"
        case .dataStorage: return "数据存储"
        }
    }

    var icon: String {
        switch self {
        case .length: return "ruler"
        case .mass: return "scalemass"
        case .time: return "clock"
        case .temperature: return "thermometer"
        case .area: return "square.grid.2x2"
        case .volume: return "cube"
        case .speed: return "speedometer"
        case .pressure: return "gauge"
        case .energy: return "bolt"
        case .power: return "plug"
        case .dataStorage: return "internaldrive"
        }
    }

    var hex: String {
        switch self {
        case .length: return "#4F8DF7"
        case .mass: return "#8E6BF0"
        case .time: return "#F2994A"
        case .temperature: return "#EB5757"
        case .area: return "#27AE60"
        case .volume: return "#2D9CDB"
        case .speed: return "#E2B93B"
        case .pressure: return "#56CCB2"
        case .energy: return "#F2718B"
        case .power: return "#9B6CE8"
        case .dataStorage: return "#5B7C99"
        }
    }

    var defaultUnitID: String {
        switch self {
        case .length: return "m"
        case .mass: return "kg"
        case .time: return "s"
        case .temperature: return "c"
        case .area: return "m2"
        case .volume: return "l"
        case .speed: return "kmh"
        case .pressure: return "kpa"
        case .energy: return "kwh"
        case .power: return "kw"
        case .dataStorage: return "mb"
        }
    }

    var hint: String {
        switch self {
        case .length: return "以米为基准，覆盖公制、英制与天文尺度"
        case .mass: return "以千克为基准，覆盖日常与微观质量"
        case .time: return "以秒为基准，覆盖纳秒到世纪"
        case .temperature: return "仿射换算，覆盖摄氏/华氏/开尔文/兰氏"
        case .area: return "以平方米为基准，含亩/英亩/公顷"
        case .volume: return "以立方米为基准，含中西式容量单位"
        case .speed: return "以米每秒为基准，含节与马赫"
        case .pressure: return "以帕斯卡为基准，含大气压与英制单位"
        case .energy: return "以焦耳为基准，含热量与电功单位"
        case .power: return "以瓦特为基准，含马力与热功率"
        case .dataStorage: return "以字节为基准，区分十进制与二进制进位"
        }
    }
}

// MARK: - 单位模型

struct UnitMasterUnit: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var symbol: String
    var factor: Double
    var offset: Double
    var note: String
    var category: UnitMasterCategory
}

// MARK: - 历史记录

struct UnitMasterHistoryEntry: Codable, Identifiable, Hashable {
    var id: String
    var category: UnitMasterCategory
    var fromSymbol: String
    var toSymbol: String
    var input: Double
    var output: Double
    var date: Date
    var source: String
}

// MARK: - 自定义公式

struct UnitMasterFormula: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var expression: String
    var note: String
    var isFavorite: Bool
    var sampleX: Double
    var createdAt: Date
}

// MARK: - 快捷入口

struct UnitMasterQuick: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var category: UnitMasterCategory
    var fromID: String
    var toID: String
    var sample: Double
}

// MARK: - 批量模式

enum UnitMasterBatchMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case allUnits
    case singleTarget

    var id: String { rawValue }

    var label: String {
        switch self {
        case .allUnits: return "换算到全部单位"
        case .singleTarget: return "多值→指定单位"
        }
    }
}

// MARK: - 单位目录（数据量大，每类 4+）

enum UnitMasterCatalog {
    static func units(for category: UnitMasterCategory) -> [UnitMasterUnit] {
        switch category {
        case .length:
            return [
                unit(.length, id: "mm", name: "毫米", symbol: "mm", factor: 0.001),
                unit(.length, id: "cm", name: "厘米", symbol: "cm", factor: 0.01),
                unit(.length, id: "dm", name: "分米", symbol: "dm", factor: 0.1),
                unit(.length, id: "m", name: "米", symbol: "m", factor: 1, note: "SI 基本单位"),
                unit(.length, id: "km", name: "千米", symbol: "km", factor: 1000),
                unit(.length, id: "in", name: "英寸", symbol: "in", factor: 0.0254),
                unit(.length, id: "ft", name: "英尺", symbol: "ft", factor: 0.3048),
                unit(.length, id: "yd", name: "码", symbol: "yd", factor: 0.9144),
                unit(.length, id: "mi", name: "英里", symbol: "mi", factor: 1609.344),
                unit(.length, id: "nmi", name: "海里", symbol: "nmi", factor: 1852),
                unit(.length, id: "um", name: "微米", symbol: "µm", factor: 1e-6),
                unit(.length, id: "nm", name: "纳米", symbol: "nm", factor: 1e-9),
                unit(.length, id: "ly", name: "光年", symbol: "ly", factor: 9.4607304725808e15),
                unit(.length, id: "au", name: "天文单位", symbol: "AU", factor: 1.495978707e11),
                unit(.length, id: "pc", name: "秒差距", symbol: "pc", factor: 3.0856775814913673e16)
            ]
        case .mass:
            return [
                unit(.mass, id: "mg", name: "毫克", symbol: "mg", factor: 1e-6),
                unit(.mass, id: "g", name: "克", symbol: "g", factor: 0.001),
                unit(.mass, id: "kg", name: "千克", symbol: "kg", factor: 1, note: "SI 基本单位"),
                unit(.mass, id: "t", name: "公吨", symbol: "t", factor: 1000),
                unit(.mass, id: "oz", name: "盎司", symbol: "oz", factor: 0.028349523125),
                unit(.mass, id: "lb", name: "磅", symbol: "lb", factor: 0.45359237),
                unit(.mass, id: "st", name: "英石", symbol: "st", factor: 6.35029318),
                unit(.mass, id: "ct", name: "克拉", symbol: "ct", factor: 0.0002),
                unit(.mass, id: "gr", name: "格令", symbol: "gr", factor: 6.479891e-5),
                unit(.mass, id: "tonus", name: "美吨", symbol: "ton(US)", factor: 907.18474),
                unit(.mass, id: "tonuk", name: "英吨", symbol: "ton(UK)", factor: 1016.0469088),
                unit(.mass, id: "amu", name: "原子质量单位", symbol: "u", factor: 1.66053906660e-27)
            ]
        case .time:
            return [
                unit(.time, id: "ns", name: "纳秒", symbol: "ns", factor: 1e-9),
                unit(.time, id: "us", name: "微秒", symbol: "µs", factor: 1e-6),
                unit(.time, id: "ms", name: "毫秒", symbol: "ms", factor: 0.001),
                unit(.time, id: "s", name: "秒", symbol: "s", factor: 1, note: "SI 基本单位"),
                unit(.time, id: "min", name: "分钟", symbol: "min", factor: 60),
                unit(.time, id: "h", name: "小时", symbol: "h", factor: 3600),
                unit(.time, id: "d", name: "天", symbol: "d", factor: 86400),
                unit(.time, id: "wk", name: "周", symbol: "wk", factor: 604800),
                unit(.time, id: "fn", name: "双周", symbol: "fn", factor: 1209600),
                unit(.time, id: "mo", name: "月（平均）", symbol: "mo", factor: 2629746),
                unit(.time, id: "yr", name: "年（平均）", symbol: "yr", factor: 31556952),
                unit(.time, id: "dec", name: "十年", symbol: "dec", factor: 315569520),
                unit(.time, id: "cent", name: "世纪", symbol: "cent", factor: 3155695200)
            ]
        case .temperature:
            return [
                unit(.temperature, id: "c", name: "摄氏度", symbol: "°C", factor: 1, offset: 0, note: "基准温标"),
                unit(.temperature, id: "f", name: "华氏度", symbol: "°F", factor: 5.0 / 9.0, offset: -32.0 * 5.0 / 9.0),
                unit(.temperature, id: "k", name: "开尔文", symbol: "K", factor: 1, offset: -273.15, note: "SI 基本单位"),
                unit(.temperature, id: "r", name: "兰氏度", symbol: "°R", factor: 5.0 / 9.0, offset: -273.15)
            ]
        case .area:
            return [
                unit(.area, id: "mm2", name: "平方毫米", symbol: "mm²", factor: 1e-6),
                unit(.area, id: "cm2", name: "平方厘米", symbol: "cm²", factor: 1e-4),
                unit(.area, id: "dm2", name: "平方分米", symbol: "dm²", factor: 0.01),
                unit(.area, id: "m2", name: "平方米", symbol: "m²", factor: 1, note: "SI 导出单位"),
                unit(.area, id: "a", name: "公亩", symbol: "a", factor: 100),
                unit(.area, id: "ha", name: "公顷", symbol: "ha", factor: 10000),
                unit(.area, id: "km2", name: "平方千米", symbol: "km²", factor: 1e6),
                unit(.area, id: "in2", name: "平方英寸", symbol: "in²", factor: 0.00064516),
                unit(.area, id: "ft2", name: "平方英尺", symbol: "ft²", factor: 0.09290304),
                unit(.area, id: "yd2", name: "平方码", symbol: "yd²", factor: 0.83612736),
                unit(.area, id: "ac", name: "英亩", symbol: "ac", factor: 4046.8564224),
                unit(.area, id: "mi2", name: "平方英里", symbol: "mi²", factor: 2589988.110336),
                unit(.area, id: "mu", name: "亩", symbol: "亩", factor: 666.6666666666666)
            ]
        case .volume:
            return [
                unit(.volume, id: "mm3", name: "立方毫米", symbol: "mm³", factor: 1e-9),
                unit(.volume, id: "cm3", name: "立方厘米", symbol: "cm³", factor: 1e-6),
                unit(.volume, id: "ml", name: "毫升", symbol: "mL", factor: 1e-6),
                unit(.volume, id: "dl", name: "分升", symbol: "dL", factor: 1e-4),
                unit(.volume, id: "l", name: "升", symbol: "L", factor: 0.001),
                unit(.volume, id: "m3", name: "立方米", symbol: "m³", factor: 1, note: "SI 导出单位"),
                unit(.volume, id: "galus", name: "美制加仑", symbol: "gal(US)", factor: 0.003785411784),
                unit(.volume, id: "galuk", name: "英制加仑", symbol: "gal(UK)", factor: 0.00454609),
                unit(.volume, id: "qt", name: "夸脱", symbol: "qt", factor: 0.000946352946),
                unit(.volume, id: "pt", name: "品脱", symbol: "pt", factor: 0.000473176473),
                unit(.volume, id: "cup", name: "杯", symbol: "cup", factor: 0.0002365882365),
                unit(.volume, id: "floz", name: "液量盎司", symbol: "fl oz", factor: 2.95735295625e-5),
                unit(.volume, id: "tbsp", name: "汤匙", symbol: "tbsp", factor: 1.478676478125e-5),
                unit(.volume, id: "tsp", name: "茶匙", symbol: "tsp", factor: 4.92892159375e-6),
                unit(.volume, id: "bbl", name: "桶（石油）", symbol: "bbl", factor: 0.158987294928),
                unit(.volume, id: "in3", name: "立方英寸", symbol: "in³", factor: 1.6387064e-5),
                unit(.volume, id: "ft3", name: "立方英尺", symbol: "ft³", factor: 0.028316846592)
            ]
        case .speed:
            return [
                unit(.speed, id: "cms", name: "厘米每秒", symbol: "cm/s", factor: 0.01),
                unit(.speed, id: "mps", name: "米每秒", symbol: "m/s", factor: 1, note: "SI 导出单位"),
                unit(.speed, id: "kmh", name: "千米每时", symbol: "km/h", factor: 1.0 / 3.6),
                unit(.speed, id: "mph", name: "英里每时", symbol: "mph", factor: 0.44704),
                unit(.speed, id: "kn", name: "节", symbol: "kn", factor: 1852.0 / 3600.0),
                unit(.speed, id: "fts", name: "英尺每秒", symbol: "ft/s", factor: 0.3048),
                unit(.speed, id: "mach", name: "马赫（20°C）", symbol: "Ma", factor: 343),
                unit(.speed, id: "light", name: "光速", symbol: "c", factor: 299792458)
            ]
        case .pressure:
            return [
                unit(.pressure, id: "pa", name: "帕斯卡", symbol: "Pa", factor: 1, note: "SI 导出单位"),
                unit(.pressure, id: "hpa", name: "百帕", symbol: "hPa", factor: 100),
                unit(.pressure, id: "kpa", name: "千帕", symbol: "kPa", factor: 1000),
                unit(.pressure, id: "mpa", name: "兆帕", symbol: "MPa", factor: 1e6),
                unit(.pressure, id: "bar", name: "巴", symbol: "bar", factor: 1e5),
                unit(.pressure, id: "mbar", name: "毫巴", symbol: "mbar", factor: 100),
                unit(.pressure, id: "atm", name: "标准大气压", symbol: "atm", factor: 101325),
                unit(.pressure, id: "torr", name: "托", symbol: "Torr", factor: 133.32236842105263),
                unit(.pressure, id: "mmhg", name: "毫米汞柱", symbol: "mmHg", factor: 133.322387415),
                unit(.pressure, id: "psi", name: "磅力每平方英寸", symbol: "psi", factor: 6894.757293168361),
                unit(.pressure, id: "inhg", name: "英寸汞柱", symbol: "inHg", factor: 3386.389),
                unit(.pressure, id: "kgfcm2", name: "千克力每平方厘米", symbol: "kgf/cm²", factor: 98066.5)
            ]
        case .energy:
            return [
                unit(.energy, id: "j", name: "焦耳", symbol: "J", factor: 1, note: "SI 导出单位"),
                unit(.energy, id: "kj", name: "千焦", symbol: "kJ", factor: 1000),
                unit(.energy, id: "mj", name: "兆焦", symbol: "MJ", factor: 1e6),
                unit(.energy, id: "cal", name: "卡", symbol: "cal", factor: 4.184),
                unit(.energy, id: "kcal", name: "千卡", symbol: "kcal", factor: 4184),
                unit(.energy, id: "wh", name: "瓦时", symbol: "Wh", factor: 3600),
                unit(.energy, id: "kwh", name: "千瓦时", symbol: "kWh", factor: 3.6e6),
                unit(.energy, id: "ev", name: "电子伏", symbol: "eV", factor: 1.602176634e-19),
                unit(.energy, id: "btu", name: "英热单位", symbol: "BTU", factor: 1055.05585262),
                unit(.energy, id: "ftlb", name: "英尺磅", symbol: "ft·lb", factor: 1.3558179483314004),
                unit(.energy, id: "erg", name: "尔格", symbol: "erg", factor: 1e-7),
                unit(.energy, id: "th", name: "色姆", symbol: "th", factor: 105505585.262)
            ]
        case .power:
            return [
                unit(.power, id: "w", name: "瓦特", symbol: "W", factor: 1, note: "SI 导出单位"),
                unit(.power, id: "kw", name: "千瓦", symbol: "kW", factor: 1000),
                unit(.power, id: "mw", name: "兆瓦", symbol: "MW", factor: 1e6),
                unit(.power, id: "gw", name: "吉瓦", symbol: "GW", factor: 1e9),
                unit(.power, id: "hp", name: "英制马力", symbol: "hp", factor: 745.6998715822702),
                unit(.power, id: "ps", name: "公制马力", symbol: "PS", factor: 735.49875),
                unit(.power, id: "btuh", name: "英热单位每时", symbol: "BTU/h", factor: 0.2930710701722222),
                unit(.power, id: "cals", name: "卡每秒", symbol: "cal/s", factor: 4.184),
                unit(.power, id: "ftlbs", name: "英尺磅每秒", symbol: "ft·lb/s", factor: 1.3558179483314004),
                unit(.power, id: "kcalh", name: "千卡每时", symbol: "kcal/h", factor: 1.163)
            ]
        case .dataStorage:
            return [
                unit(.dataStorage, id: "bit", name: "比特", symbol: "bit", factor: 0.125),
                unit(.dataStorage, id: "byte", name: "字节", symbol: "B", factor: 1, note: "基准单位"),
                unit(.dataStorage, id: "kb", name: "千字节", symbol: "KB", factor: 1000),
                unit(.dataStorage, id: "mb", name: "兆字节", symbol: "MB", factor: 1e6),
                unit(.dataStorage, id: "gb", name: "吉字节", symbol: "GB", factor: 1e9),
                unit(.dataStorage, id: "tb", name: "太字节", symbol: "TB", factor: 1e12),
                unit(.dataStorage, id: "pb", name: "拍字节", symbol: "PB", factor: 1e15),
                unit(.dataStorage, id: "kib", name: "二进制千字节", symbol: "KiB", factor: 1024),
                unit(.dataStorage, id: "mib", name: "二进制兆字节", symbol: "MiB", factor: 1048576),
                unit(.dataStorage, id: "gib", name: "二进制吉字节", symbol: "GiB", factor: 1073741824),
                unit(.dataStorage, id: "tib", name: "二进制太字节", symbol: "TiB", factor: 1099511627776),
                unit(.dataStorage, id: "pib", name: "二进制拍字节", symbol: "PiB", factor: 1125899906842624)
            ]
        }
    }

    static let quickEntries: [UnitMasterQuick] = [
        UnitMasterQuick(id: "q1", title: "厘米→英寸", category: .length, fromID: "cm", toID: "in", sample: 30),
        UnitMasterQuick(id: "q2", title: "千米→英里", category: .length, fromID: "km", toID: "mi", sample: 10),
        UnitMasterQuick(id: "q3", title: "公斤→磅", category: .mass, fromID: "kg", toID: "lb", sample: 70),
        UnitMasterQuick(id: "q4", title: "摄氏→华氏", category: .temperature, fromID: "c", toID: "f", sample: 25),
        UnitMasterQuick(id: "q5", title: "华氏→摄氏", category: .temperature, fromID: "f", toID: "c", sample: 98.6),
        UnitMasterQuick(id: "q6", title: "公里/时→英里/时", category: .speed, fromID: "kmh", toID: "mph", sample: 100),
        UnitMasterQuick(id: "q7", title: "升→美制加仑", category: .volume, fromID: "l", toID: "galus", sample: 10),
        UnitMasterQuick(id: "q8", title: "平方米→平方英尺", category: .area, fromID: "m2", toID: "ft2", sample: 100),
        UnitMasterQuick(id: "q9", title: "GB→GiB", category: .dataStorage, fromID: "gb", toID: "gib", sample: 512),
        UnitMasterQuick(id: "q10", title: "千瓦时→焦耳", category: .energy, fromID: "kwh", toID: "j", sample: 1)
    ]

    static let formulaPresets: [UnitMasterFormula] = {
        let now = Date()
        return [
            UnitMasterFormula(id: "preset1", name: "华氏→摄氏", expression: "(x - 32) * 5 / 9", note: "华氏温度转摄氏温度", isFavorite: true, sampleX: 98.6, createdAt: now),
            UnitMasterFormula(id: "preset2", name: "摄氏→华氏", expression: "x * 9 / 5 + 32", note: "摄氏温度转华氏温度", isFavorite: true, sampleX: 25, createdAt: now),
            UnitMasterFormula(id: "preset3", name: "公里→英里", expression: "x * 0.621371192", note: "公里换算英里", isFavorite: false, sampleX: 10, createdAt: now),
            UnitMasterFormula(id: "preset4", name: "公斤→磅", expression: "x * 2.204622622", note: "千克换算磅", isFavorite: true, sampleX: 70, createdAt: now),
            UnitMasterFormula(id: "preset5", name: "圆周长", expression: "2 * pi * x", note: "已知半径求周长", isFavorite: false, sampleX: 1, createdAt: now),
            UnitMasterFormula(id: "preset6", name: "圆面积", expression: "pi * x ^ 2", note: "已知半径求面积", isFavorite: false, sampleX: 1, createdAt: now),
            UnitMasterFormula(id: "preset7", name: "华氏→开尔文", expression: "(x - 32) * 5 / 9 + 273.15", note: "华氏温度转开尔文", isFavorite: false, sampleX: 32, createdAt: now)
        ]
    }()

    private static func unit(_ category: UnitMasterCategory,
                             id: String,
                             name: String,
                             symbol: String,
                             factor: Double,
                             offset: Double = 0,
                             note: String = "") -> UnitMasterUnit {
        UnitMasterUnit(id: id, name: name, symbol: symbol, factor: factor,
                       offset: offset, note: note, category: category)
    }
}

// MARK: - 表达式求值器（自定义公式，支持 + - * / ^、括号、pi/e）

private struct UnitMasterExpressionEvaluator {
    private let chars: [Character]
    private let x: Double
    private var index: Int = 0
    private var failed = false

    init(_ source: String, x: Double) {
        self.chars = Array(source)
        self.x = x
    }

    mutating func result() -> Double? {
        guard let value = parseExpression(), !failed, index == chars.count, value.isFinite else {
            return nil
        }
        return value
    }

    private var current: Character? { index < chars.count ? chars[index] : nil }

    private mutating func skipSpaces() {
        while let c = current, c == " " || c == "\t" || c == "\n" || c == "\r" {
            index += 1
        }
    }

    private mutating func consume(_ target: Character) -> Bool {
        skipSpaces()
        if current == target {
            index += 1
            return true
        }
        return false
    }

    private mutating func parseExpression() -> Double? {
        guard var left = parseTerm() else { failed = true; return nil }
        while true {
            skipSpaces()
            guard let op = current, op == "+" || op == "-" else { break }
            index += 1
            guard let right = parseTerm() else { failed = true; return nil }
            left = op == "+" ? left + right : left - right
        }
        return left
    }

    private mutating func parseTerm() -> Double? {
        guard var left = parsePower() else { failed = true; return nil }
        while true {
            skipSpaces()
            guard let op = current, op == "*" || op == "/" else { break }
            index += 1
            guard let right = parsePower() else { failed = true; return nil }
            if op == "/" && right == 0 { failed = true; return nil }
            left = op == "*" ? left * right : left / right
        }
        return left
    }

    private mutating func parsePower() -> Double? {
        guard var left = parseUnary() else { failed = true; return nil }
        while true {
            skipSpaces()
            guard current == "^" else { break }
            index += 1
            guard let right = parseUnary() else { failed = true; return nil }
            left = pow(left, right)
        }
        return left
    }

    private mutating func parseUnary() -> Double? {
        skipSpaces()
        if current == "+" {
            index += 1
            return parseUnary()
        }
        if current == "-" {
            index += 1
            guard let value = parseUnary() else { failed = true; return nil }
            return -value
        }
        return parsePrimary()
    }

    private mutating func parsePrimary() -> Double? {
        skipSpaces()
        guard let c = current else { failed = true; return nil }

        if c == "(" {
            index += 1
            guard let value = parseExpression() else { failed = true; return nil }
            guard consume(")") else { failed = true; return nil }
            return value
        }

        if c == "x" || c == "X" {
            index += 1
            return x
        }

        if c == "." || c.isNumber {
            var text = ""
            while let ch = current, ch.isNumber || ch == "." {
                text.append(ch)
                index += 1
            }
            if let e = current, e == "e" || e == "E" {
                var exponent = ""
                var probe = index + 1
                if probe < chars.count && (chars[probe] == "+" || chars[probe] == "-") {
                    exponent.append(chars[probe])
                    probe += 1
                }
                var hasDigit = false
                while probe < chars.count, chars[probe].isNumber {
                    exponent.append(chars[probe])
                    probe += 1
                    hasDigit = true
                }
                if hasDigit {
                    text.append(e)
                    text.append(contentsOf: exponent)
                    index = probe
                }
            }
            guard let value = Double(text) else { failed = true; return nil }
            return value
        }

        if c.isLetter {
            var name = ""
            while let ch = current, ch.isLetter {
                name.append(ch)
                index += 1
            }
            switch name.lowercased() {
            case "pi": return Double.pi
            case "e": return 1.0
            default: failed = true; return nil
            }
        }

        failed = true
        return nil
    }
}

// MARK: - 核心类

final class UnitMasterCore: ObservableObject {
    static let shared = UnitMasterCore()

    @Published var selectedCategory: UnitMasterCategory
    @Published var fromUnitID: String
    @Published var toUnitID: String
    @Published var inputText: String
    @Published var history: [UnitMasterHistoryEntry]
    @Published var formulas: [UnitMasterFormula]
    @Published var batchText: String
    @Published var batchSourceID: String
    @Published var batchTargetID: String
    @Published var batchMode: UnitMasterBatchMode
    @Published var totalConversions: Int
    @Published var toastMessage: String

    private let kCategory = "unitmaster.category"
    private let kFrom = "unitmaster.from"
    private let kTo = "unitmaster.to"
    private let kInput = "unitmaster.input"
    private let kHistory = "unitmaster.history"
    private let kFormulas = "unitmaster.formulas"
    private let kBatchText = "unitmaster.batchtext"
    private let kBatchSource = "unitmaster.batchsource"
    private let kBatchTarget = "unitmaster.batchtarget"
    private let kBatchMode = "unitmaster.batchmode"
    private let kTotal = "unitmaster.total"
    private let historyLimit = 120

    private init() {
        let defaults = UserDefaults.standard
        let storedCategory = defaults.string(forKey: kCategory).flatMap(UnitMasterCategory.init(rawValue:)) ?? .length
        selectedCategory = storedCategory
        let units = UnitMasterCatalog.units(for: storedCategory)
        let defaultFrom = defaults.string(forKey: kFrom)
        let defaultTo = defaults.string(forKey: kTo)
        let resolvedFrom = units.contains(where: { $0.id == defaultFrom }) ? (defaultFrom ?? storedCategory.defaultUnitID) : storedCategory.defaultUnitID
        let fallbackTo = units.first(where: { $0.id != resolvedFrom })?.id ?? storedCategory.defaultUnitID
        let resolvedTo = units.contains(where: { $0.id == defaultTo }) ? (defaultTo ?? fallbackTo) : fallbackTo
        fromUnitID = resolvedFrom
        toUnitID = resolvedTo
        inputText = defaults.string(forKey: kInput) ?? "1"
        history = defaults.loadJSON([UnitMasterHistoryEntry].self, key: kHistory) ?? []
        let resolvedFormulas: [UnitMasterFormula]
        if let storedFormulas = defaults.loadJSON([UnitMasterFormula].self, key: kFormulas) {
            resolvedFormulas = storedFormulas
        } else {
            resolvedFormulas = UnitMasterCatalog.formulaPresets
            defaults.set(try? JSONEncoder().encode(resolvedFormulas), forKey: kFormulas)
        }
        formulas = resolvedFormulas
        batchText = defaults.string(forKey: kBatchText) ?? "1\n10\n100\n1000"
        let batchUnits = units
        let storedBatchSource = defaults.string(forKey: kBatchSource)
        let storedBatchTarget = defaults.string(forKey: kBatchTarget)
        batchSourceID = batchUnits.contains(where: { $0.id == storedBatchSource }) ? (storedBatchSource ?? storedCategory.defaultUnitID) : storedCategory.defaultUnitID
        batchTargetID = batchUnits.contains(where: { $0.id == storedBatchTarget }) ? (storedBatchTarget ?? batchUnits.first?.id ?? storedCategory.defaultUnitID) : (batchUnits.first?.id ?? storedCategory.defaultUnitID)
        batchMode = defaults.loadJSON(UnitMasterBatchMode.self, key: kBatchMode) ?? .allUnits
        totalConversions = defaults.loadJSON(Int.self, key: kTotal) ?? 0
        toastMessage = ""
    }

    // MARK: 换算核心

    var currentUnits: [UnitMasterUnit] {
        UnitMasterCatalog.units(for: selectedCategory)
    }

    var fromUnit: UnitMasterUnit {
        currentUnits.first(where: { $0.id == fromUnitID }) ?? currentUnits.first ?? UnitMasterCatalog.units(for: selectedCategory)[0]
    }

    var toUnit: UnitMasterUnit {
        currentUnits.first(where: { $0.id == toUnitID }) ?? currentUnits.first ?? UnitMasterCatalog.units(for: selectedCategory)[0]
    }

    func unit(withID id: String) -> UnitMasterUnit? {
        currentUnits.first(where: { $0.id == id })
    }

    func unit(withSymbol symbol: String, category: UnitMasterCategory) -> UnitMasterUnit? {
        UnitMasterCatalog.units(for: category).first(where: { $0.symbol == symbol })
    }

    /// 仿射换算：base = value * factor + offset；result = (base - to.offset) / to.factor
    static func convert(_ value: Double, from: UnitMasterUnit, to: UnitMasterUnit) -> Double {
        let base = value * from.factor + from.offset
        return (base - to.offset) / to.factor
    }

    func convert(_ value: Double, from: UnitMasterUnit, to: UnitMasterUnit) -> Double {
        UnitMasterCore.convert(value, from: from, to: to)
    }

    var convertedValue: Double? {
        guard let value = UnitMasterCore.parseNumber(inputText) else { return nil }
        let result = convert(value, from: fromUnit, to: toUnit)
        return result.isFinite ? result : nil
    }

    static func parseNumber(_ raw: String) -> Double? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.contains("/") {
            let pieces = text.split(separator: "/", maxSplits: 1)
            if pieces.count == 2,
               let numerator = Double(String(pieces[0]).trimmingCharacters(in: .whitespaces)),
               let denominator = Double(String(pieces[1]).trimmingCharacters(in: .whitespaces)),
               denominator != 0 {
                return numerator / denominator
            }
            return nil
        }
        return Double(text)
    }

    static func formatValue(_ value: Double) -> String {
        if !value.isFinite { return "—" }
        if value == 0 { return "0" }
        let magnitude = Swift.abs(value)
        if magnitude >= 1e12 || magnitude < 1e-6 {
            return String(format: "%.*g", 10, value)
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 10
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    // MARK: 选择与交互

    func setCategory(_ category: UnitMasterCategory) {
        selectedCategory = category
        let units = UnitMasterCatalog.units(for: category)
        fromUnitID = category.defaultUnitID
        toUnitID = units.first(where: { $0.id != fromUnitID })?.id ?? (units.first?.id ?? category.defaultUnitID)
        batchSourceID = category.defaultUnitID
        batchTargetID = units.first?.id ?? category.defaultUnitID
        persistSelection()
    }

    func setFromUnit(_ id: String) {
        guard unit(withID: id) != nil else { return }
        fromUnitID = id
        persistSelection()
    }

    func setToUnit(_ id: String) {
        guard unit(withID: id) != nil else { return }
        toUnitID = id
        persistSelection()
    }

    func setBatchSource(_ id: String) {
        guard unit(withID: id) != nil else { return }
        batchSourceID = id
        persistBatch()
    }

    func setBatchTarget(_ id: String) {
        guard unit(withID: id) != nil else { return }
        batchTargetID = id
        persistBatch()
    }

    func swapUnits() {
        let old = fromUnitID
        fromUnitID = toUnitID
        toUnitID = old
        persistSelection()
        showToast("已交换单位")
    }

    func applyQuick(_ quick: UnitMasterQuick) {
        selectedCategory = quick.category
        fromUnitID = quick.fromID
        toUnitID = quick.toID
        inputText = UnitMasterCore.formatValue(quick.sample)
        persistSelection()
        persistInput()
        showToast("已载入：\(quick.title)")
    }

    func applyHistory(_ entry: UnitMasterHistoryEntry) {
        selectedCategory = entry.category
        if let from = unit(withSymbol: entry.fromSymbol, category: entry.category) { fromUnitID = from.id }
        if let to = unit(withSymbol: entry.toSymbol, category: entry.category) { toUnitID = to.id }
        inputText = UnitMasterCore.formatValue(entry.input)
        persistSelection()
        persistInput()
        showToast("已恢复到换算面板")
    }

    // MARK: 历史

    func commitHistory(source: String = "直接换算") {
        guard let value = convertedValue else {
            showToast("请输入有效数值")
            return
        }
        let entry = UnitMasterHistoryEntry(
            id: UUID().uuidString,
            category: selectedCategory,
            fromSymbol: fromUnit.symbol,
            toSymbol: toUnit.symbol,
            input: value,
            output: convert(value, from: fromUnit, to: toUnit),
            date: Date(),
            source: source
        )
        insertHistory(entry)
    }

    func commitHistory(input: Double, from: UnitMasterUnit, to: UnitMasterUnit, source: String) {
        let output = convert(input, from: from, to: to)
        guard output.isFinite else { return }
        let entry = UnitMasterHistoryEntry(
            id: UUID().uuidString,
            category: from.category,
            fromSymbol: from.symbol,
            toSymbol: to.symbol,
            input: input,
            output: output,
            date: Date(),
            source: source
        )
        insertHistory(entry)
    }

    private func insertHistory(_ entry: UnitMasterHistoryEntry) {
        history.insert(entry, at: 0)
        if history.count > historyLimit {
            history = Array(history.prefix(historyLimit))
        }
        totalConversions += 1
        persistHistory()
        persistTotal()
        showToast("已保存到历史记录")
    }

    func deleteHistory(id: String) {
        history.removeAll(where: { $0.id == id })
        persistHistory()
        showToast("已删除该记录")
    }

    func clearHistory() {
        history.removeAll()
        persistHistory()
        showToast("历史已清空")
    }

    // MARK: 自定义公式

    @discardableResult
    func addFormula(name: String, expression: String, note: String, sampleX: Double) -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedExpression = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedExpression.isEmpty else {
            showToast("名称与表达式不能为空")
            return false
        }
        guard evaluateExpression(trimmedExpression, x: sampleX) != nil else {
            showToast("表达式无法求值，请检查语法")
            return false
        }
        let formula = UnitMasterFormula(
            id: UUID().uuidString,
            name: trimmedName,
            expression: trimmedExpression,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            isFavorite: false,
            sampleX: sampleX,
            createdAt: Date()
        )
        formulas.insert(formula, at: 0)
        persistFormulas()
        showToast("公式已收藏")
        return true
    }

    func updateFormula(_ formula: UnitMasterFormula) {
        guard let index = formulas.firstIndex(where: { $0.id == formula.id }) else { return }
        formulas[index] = formula
        persistFormulas()
        showToast("公式已更新")
    }

    func deleteFormula(id: String) {
        formulas.removeAll(where: { $0.id == id })
        persistFormulas()
        showToast("公式已删除")
    }

    func toggleFormulaFavorite(id: String) {
        guard let index = formulas.firstIndex(where: { $0.id == id }) else { return }
        formulas[index].isFavorite.toggle()
        persistFormulas()
    }

    func loadPresetFormulas() {
        var added = 0
        for preset in UnitMasterCatalog.formulaPresets {
            if !formulas.contains(where: { $0.id == preset.id }) {
                formulas.append(preset)
                added += 1
            }
        }
        persistFormulas()
        showToast(added > 0 ? "已载入 \(added) 条内置公式" : "内置公式已全部存在")
    }

    func evaluateExpression(_ expression: String, x: Double) -> Double? {
        var evaluator = UnitMasterExpressionEvaluator(expression, x: x)
        return evaluator.result()
    }

    func evaluateFormula(_ formula: UnitMasterFormula, x: Double) -> Double? {
        evaluateExpression(formula.expression, x: x)
    }

    // MARK: 批量换算

    func parseBatchValues() -> [Double] {
        let separators = CharacterSet(charactersIn: ",\n;；、")
        let pieces = batchText.components(separatedBy: separators)
        var result: [Double] = []
        for piece in pieces {
            if let value = UnitMasterCore.parseNumber(piece), value.isFinite {
                result.append(value)
            }
        }
        return result
    }

    func commitBatchValues(_ values: [Double]) {
        guard let source = unit(withID: batchSourceID), let target = unit(withID: batchTargetID) else {
            showToast("请先选择批量单位")
            return
        }
        for value in values {
            commitHistory(input: value, from: source, to: target, source: "批量换算")
        }
    }

    func loadBatchSample() {
        batchText = "1\n10\n100\n1000\n10000"
        persistBatch()
        showToast("已载入示例数值")
    }

    // MARK: 提示

    func showToast(_ message: String) {
        toastMessage = message
    }

    func clearToast() {
        toastMessage = ""
    }

    // MARK: 持久化

    func persistInput() {
        UserDefaults.standard.set(inputText, forKey: kInput)
    }

    private func persistSelection() {
        let defaults = UserDefaults.standard
        defaults.set(selectedCategory.rawValue, forKey: kCategory)
        defaults.set(fromUnitID, forKey: kFrom)
        defaults.set(toUnitID, forKey: kTo)
    }

    private func persistHistory() {
        UserDefaults.standard.set(try? JSONEncoder().encode(history), forKey: kHistory)
    }

    private func persistFormulas() {
        UserDefaults.standard.set(try? JSONEncoder().encode(formulas), forKey: kFormulas)
    }

    private func persistBatch() {
        let defaults = UserDefaults.standard
        defaults.set(batchText, forKey: kBatchText)
        defaults.set(batchSourceID, forKey: kBatchSource)
        defaults.set(batchTargetID, forKey: kBatchTarget)
        defaults.set(try? JSONEncoder().encode(batchMode), forKey: kBatchMode)
    }

    func persistBatchText() {
        persistBatch()
    }

    func persistBatchMode() {
        persistBatch()
    }

    func persistBatchUnits() {
        persistBatch()
    }

    private func persistTotal() {
        UserDefaults.standard.set(try? JSONEncoder().encode(totalConversions), forKey: kTotal)
    }
}

// MARK: - UserDefaults JSON 便捷读写

private extension UserDefaults {
    func loadJSON<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
