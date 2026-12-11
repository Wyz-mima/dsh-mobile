import Foundation
import UIKit

// MARK: - 数据模型（全部加 LC 模块前缀）

/// 中国传统节日：以农历月/日定义
struct LCFestival: Identifiable, Hashable {
    let id: String
    let name: String
    let lunarMonth: Int
    let lunarDay: Int
    let note: String

    init(name: String, month: Int, day: Int, note: String) {
        self.id = "\(month)-\(day)-\(name)"
        self.name = name
        self.lunarMonth = month
        self.lunarDay = day
        self.note = note
    }
}

/// 二十四节气静态描述
struct LCSolarTerm: Identifiable, Hashable {
    let id: Int
    let name: String
    let month: Int          // 大致公历月份
    let season: String      // 所属季节
    let phenology: String   // 物候简介
}

/// 某年某节气的具体公历日期
struct LCSolarTermEntry: Identifiable {
    let id: Int
    let term: LCSolarTerm
    let date: Date
}

/// 某一天的完整历法信息
struct LCDayInfo {
    let date: Date
    let gregorianYear: Int
    let gregorianMonth: Int
    let gregorianDay: Int
    let lunarYear: Int
    let lunarMonth: Int
    let lunarDay: Int
    let isLeapMonth: Bool
    let lunarMonthName: String
    let lunarDayName: String
    let ganZhiYear: String
    let zodiac: String
    let solarTerm: String?
    let festival: LCFestival?
    let yi: String
    let ji: String
}

// MARK: - 核心算法封装

enum LunarCalendarCore {

    static let gregorian = Calendar(identifier: .gregorian)
    static let chinese = Calendar(identifier: .chinese)

    // 干支、生肖、月日名称表
    static let stems = ["甲", "乙", "丙", "丁", "戊", "己", "庚", "辛", "壬", "癸"]
    static let branches = ["子", "丑", "寅", "卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥"]
    static let zodiacs = ["鼠", "牛", "虎", "兔", "龙", "蛇", "马", "羊", "猴", "鸡", "狗", "猪"]
    static let lunarMonthNames = ["正月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "冬月", "腊月"]
    static let lunarDayNames = [
        "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
        "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
        "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"
    ]

    // 二十四节气（按公历顺序：小寒起）
    static let solarTerms: [LCSolarTerm] = [
        LCSolarTerm(id: 0,  name: "小寒", month: 1,  season: "冬", phenology: "雁北乡，鹊始巢，雉始雊"),
        LCSolarTerm(id: 1,  name: "大寒", month: 1,  season: "冬", phenology: "鸡始乳，征鸟厉疾，水泽腹坚"),
        LCSolarTerm(id: 2,  name: "立春", month: 2,  season: "春", phenology: "东风解冻，蛰虫始振，鱼陟负冰"),
        LCSolarTerm(id: 3,  name: "雨水", month: 2,  season: "春", phenology: "獭祭鱼，候雁北，草木萌动"),
        LCSolarTerm(id: 4,  name: "惊蛰", month: 3,  season: "春", phenology: "桃始华，仓庚鸣，鹰化为鸠"),
        LCSolarTerm(id: 5,  name: "春分", month: 3,  season: "春", phenology: "玄鸟至，雷乃发声，始电"),
        LCSolarTerm(id: 6,  name: "清明", month: 4,  season: "春", phenology: "桐始华，田鼠化为鴽，虹始见"),
        LCSolarTerm(id: 7,  name: "谷雨", month: 4,  season: "春", phenology: "萍始生，鸣鸠拂其羽，戴胜降于桑"),
        LCSolarTerm(id: 8,  name: "立夏", month: 5,  season: "夏", phenology: "蝼蝈鸣，蚯蚓出，王瓜生"),
        LCSolarTerm(id: 9,  name: "小满", month: 5,  season: "夏", phenology: "苦菜秀，靡草死，麦秋至"),
        LCSolarTerm(id: 10, name: "芒种", month: 6,  season: "夏", phenology: "螳螂生，鵙始鸣，反舌无声"),
        LCSolarTerm(id: 11, name: "夏至", month: 6,  season: "夏", phenology: "鹿角解，蜩始鸣，半夏生"),
        LCSolarTerm(id: 12, name: "小暑", month: 7,  season: "夏", phenology: "温风至，蟋蟀居宇，鹰始鸷"),
        LCSolarTerm(id: 13, name: "大暑", month: 7,  season: "夏", phenology: "腐草为萤，土润溽暑，大雨时行"),
        LCSolarTerm(id: 14, name: "立秋", month: 8,  season: "秋", phenology: "凉风至，白露降，寒蝉鸣"),
        LCSolarTerm(id: 15, name: "处暑", month: 8,  season: "秋", phenology: "鹰乃祭鸟，天地始肃，禾乃登"),
        LCSolarTerm(id: 16, name: "白露", month: 9,  season: "秋", phenology: "鸿雁来，玄鸟归，群鸟养羞"),
        LCSolarTerm(id: 17, name: "秋分", month: 9,  season: "秋", phenology: "雷始收声，蛰虫坯户，水始涸"),
        LCSolarTerm(id: 18, name: "寒露", month: 10, season: "秋", phenology: "鸿雁来宾，雀入大水为蛤，菊有黄华"),
        LCSolarTerm(id: 19, name: "霜降", month: 10, season: "秋", phenology: "豺乃祭兽，草木黄落，蛰虫咸俯"),
        LCSolarTerm(id: 20, name: "立冬", month: 11, season: "冬", phenology: "水始冰，地始冻，雉入大水为蜃"),
        LCSolarTerm(id: 21, name: "小雪", month: 11, season: "冬", phenology: "虹藏不见，天气上升，闭塞成冬"),
        LCSolarTerm(id: 22, name: "大雪", month: 12, season: "冬", phenology: "鹖鴠不鸣，虎始交，荔挺出"),
        LCSolarTerm(id: 23, name: "冬至", month: 12, season: "冬", phenology: "蚯蚓结，麋角解，水泉动")
    ]

    // 节气近似公式常数（寿星公式）：21 世纪 / 20 世纪
    static let termC21 = [5.4055, 20.12, 3.87, 18.73, 5.63, 20.646, 4.81, 20.1,
                          5.52, 20.94, 5.678, 21.37, 7.108, 22.83, 7.5, 23.13,
                          7.646, 23.042, 8.318, 23.438, 7.438, 22.36, 7.18, 21.94]
    static let termC20 = [6.11, 20.12, 4.129, 18.73, 5.63, 20.646, 4.81, 20.1,
                          5.52, 20.94, 5.678, 21.37, 7.108, 22.83, 7.5, 23.13,
                          7.646, 23.042, 8.318, 23.438, 7.438, 22.36, 7.18, 21.94]

    // 传统节日表
    static let festivals: [LCFestival] = [
        LCFestival(name: "春节",   month: 1,  day: 1,  note: "农历新年，辞旧迎新"),
        LCFestival(name: "元宵节", month: 1,  day: 15, note: "上元佳节，赏灯猜谜"),
        LCFestival(name: "龙抬头", month: 2,  day: 2,  note: "二月二，剃龙头"),
        LCFestival(name: "端午节", month: 5,  day: 5,  note: "纪念屈原，赛龙舟、吃粽子"),
        LCFestival(name: "七夕",   month: 7,  day: 7,  note: "牛郎织女鹊桥相会"),
        LCFestival(name: "中元节", month: 7,  day: 15, note: "祭祀先祖，慎终追远"),
        LCFestival(name: "中秋节", month: 8,  day: 15, note: "团圆赏月，共话家常"),
        LCFestival(name: "重阳节", month: 9,  day: 9,  note: "登高望远，敬老思亲"),
        LCFestival(name: "腊八节", month: 12, day: 8,  note: "喝腊八粥，迎接新年")
    ]

    // 宜忌示例文本（仅供参考）
    static let yiSamples = ["祭祀", "祈福", "出行", "嫁娶", "开市", "动土", "安床", "读书", "纳采", "会友"]
    static let jiSamples = ["安葬", "破土", "开仓", "掘井", "词讼", "伐木", "乘船", "作灶"]

    // MARK: 干支与生肖

    /// 公历年份转干支年（1900 年起算的标准算法：1900 为庚子年）
    static func ganZhiYear(_ year: Int) -> String {
        let g = ((year - 4) % 10 + 10) % 10
        let z = ((year - 4) % 12 + 12) % 12
        return stems[g] + branches[z]
    }

    /// 公历年份转生肖
    static func zodiac(_ year: Int) -> String {
        let z = ((year - 4) % 12 + 12) % 12
        return zodiacs[z]
    }

    // MARK: 节气计算

    /// 近似计算某年某节气的公历日期（寿星公式），仅供查询参考
    static func solarTermDate(year: Int, index: Int) -> Date? {
        guard index >= 0, index < solarTerms.count else { return nil }
        let y2 = year % 100
        let c = (year >= 2000 && year < 2100) ? termC21[index] : termC20[index]
        let day = Int(Double(y2) * 0.2422 + c) - Int((y2 - 1) / 4)
        return gregorian.date(from: DateComponents(year: year, month: solarTerms[index].month, day: day))
    }

    /// 某年全部 24 节气日期
    static func solarTermsForYear(_ year: Int) -> [LCSolarTermEntry] {
        var result: [LCSolarTermEntry] = []
        for (i, term) in solarTerms.enumerated() {
            if let d = solarTermDate(year: year, index: i) {
                result.append(LCSolarTermEntry(id: i, term: term, date: d))
            }
        }
        return result
    }

    /// 判断某天是否为节气，是则返回节气名
    static func solarTermName(for date: Date) -> String? {
        let year = gregorian.component(.year, from: date)
        let md = gregorian.dateComponents([.month, .day], from: date)
        for i in 0..<solarTerms.count {
            guard let td = solarTermDate(year: year, index: i) else { continue }
            let tmd = gregorian.dateComponents([.month, .day], from: td)
            if tmd.month == md.month && tmd.day == md.day {
                return solarTerms[i].name
            }
        }
        return nil
    }

    // MARK: 农历换算

    static func lunarDayName(_ day: Int) -> String {
        if day >= 1 && day <= lunarDayNames.count { return lunarDayNames[day - 1] }
        return "\(day)日"
    }

    static func lunarMonthName(_ month: Int) -> String {
        if month >= 1 && month <= lunarMonthNames.count { return lunarMonthNames[month - 1] }
        return "\(month)月"
    }

    /// 农历年月日 -> 公历日期（省略 era 时系统默认当前纪元，适用于 1900-2050）
    static func dateFromLunar(year: Int, month: Int, day: Int) -> Date? {
        var c = DateComponents()
        c.calendar = chinese
        c.year = year
        c.month = month
        c.day = day
        c.isLeapMonth = false
        return c.calendar?.date(from: c)
    }

    // MARK: 传统节日

    /// 判断某天是否为传统节日（除夕单独按"次日为正月初一"判断）
    static func festival(for date: Date) -> LCFestival? {
        let c = chinese.dateComponents([.month, .day, .isLeapMonth], from: date)
        guard let m = c.month, let d = c.day else { return nil }
        if c.isLeapMonth == true { return nil }
        if let hit = festivals.first(where: { $0.lunarMonth == m && $0.lunarDay == d }) {
            return hit
        }
        if let tomorrow = gregorian.date(byAdding: .day, value: 1, to: date) {
            let t = chinese.dateComponents([.month, .day], from: tomorrow)
            if t.month == 1 && t.day == 1 {
                return LCFestival(name: "除夕", month: 12, day: 30, note: "岁末辞旧，守岁迎新")
            }
        }
        return nil
    }

    /// 下一个传统节日距今天数
    static func nextFestival(from date: Date = Date()) -> (festival: LCFestival, days: Int, date: Date)? {
        let lunarYear = chinese.component(.year, from: date) ?? 1900
        let today = gregorian.startOfDay(for: date)
        var best: (festival: LCFestival, days: Int, date: Date)?
        for offset in 0...2 {
            let y = lunarYear + offset
            for fest in festivals {
                guard let fd = dateFromLunar(year: y, month: fest.lunarMonth, day: fest.lunarDay) else { continue }
                let days = gregorian.dateComponents([.day], from: today, to: gregorian.startOfDay(for: fd)).day ?? -1
                if days >= 0 {
                    if best == nil || days < best!.days {
                        best = (fest, days, fd)
                    }
                }
            }
        }
        // 除夕：扫描腊月最后一天
        for offset in 0...2 {
            let y = lunarYear + offset
            if let eve = chineseNewYearEve(lunarYear: y) {
                let days = gregorian.dateComponents([.day], from: today, to: gregorian.startOfDay(for: eve)).day ?? -1
                if days >= 0 && (best == nil || days < best!.days) {
                    let f = LCFestival(name: "除夕", month: 12, day: 30, note: "岁末辞旧，守岁迎新")
                    best = (f, days, eve)
                }
            }
        }
        return best
    }

    /// 某农历年除夕（正月初一前一天）
    static func chineseNewYearEve(lunarYear: Int) -> Date? {
        guard let cn = dateFromLunar(year: lunarYear, month: 1, day: 1),
              let eve = gregorian.date(byAdding: .day, value: -1, to: cn) else { return nil }
        return eve
    }

    // MARK: 综合信息

    static func dayInfo(for date: Date) -> LCDayInfo {
        let g = gregorian.dateComponents([.year, .month, .day], from: date)
        let c = chinese.dateComponents([.year, .month, .day, .isLeapMonth], from: date)
        let gy = g.year ?? 1900
        let gm = g.month ?? 1
        let gd = g.day ?? 1
        let lm = c.month ?? 1
        let ld = c.day ?? 1
        let idx = (gm + gd) % yiSamples.count
        let jiIdx = (gm * 2 + gd) % jiSamples.count
        return LCDayInfo(
            date: date,
            gregorianYear: gy, gregorianMonth: gm, gregorianDay: gd,
            lunarYear: c.year ?? gy, lunarMonth: lm, lunarDay: ld,
            isLeapMonth: c.isLeapMonth ?? false,
            lunarMonthName: lunarMonthName(lm), lunarDayName: lunarDayName(ld),
            ganZhiYear: ganZhiYear(gy), zodiac: zodiac(gy),
            solarTerm: solarTermName(for: date),
            festival: festival(for: date),
            yi: yiSamples[idx], ji: jiSamples[jiIdx]
        )
    }

    /// 月历网格：前置 nil 占位，保证周日为第一列
    static func monthDates(for monthDate: Date) -> [Date?] {
        let comps = gregorian.dateComponents([.year, .month], from: monthDate)
        guard let year = comps.year, let month = comps.month,
              let start = gregorian.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = gregorian.range(of: .day, in: .month, for: start) else { return [] }
        let firstWeekday = gregorian.component(.weekday, from: start)
        var result: [Date?] = Array(repeating: nil, count: max(0, firstWeekday - 1))
        for day in range {
            result.append(gregorian.date(from: DateComponents(year: year, month: month, day: day)))
        }
        return result
    }

    // MARK: 格式化与分享文本

    static func shortDate(_ date: Date) -> String {
        let c = gregorian.dateComponents([.month, .day], from: date)
        return "\(c.month ?? 0)月\(c.day ?? 0)日"
    }

    static func fullDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = gregorian
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日"
        return f.string(from: date)
    }

    static func almanacText(for date: Date) -> String {
        let i = dayInfo(for: date)
        let lines = [
            "【黄历卡片】",
            fullDate(i.date),
            "农历：\(i.lunarYear)年 \(i.lunarMonthName)\(i.lunarDayName)",
            "干支生肖：\(i.ganZhiYear)年 · \(i.zodiac)",
            "节气：\(i.solarTerm ?? "无")",
            "节日：\(i.festival?.name ?? "无")",
            "宜：\(i.yi)",
            "忌：\(i.ji)",
            "（宜忌内容仅供参考）"
        ]
        return lines.joined(separator: "\n")
    }
}

// MARK: - 状态存储（本地缓存选中日期）

private let lcSelectedDateCacheKey = "LunarCalendar.selectedDate.v1"

@MainActor
final class LunarCalendarStore: ObservableObject {
    @Published var selectedDate: Date
    @Published var displayedMonth: Date
    @Published var termYear: Int

    /// 非隔离构造，便于 View 以 @StateObject 默认值创建
    nonisolated init() {
        let cal = Calendar(identifier: .gregorian)
        let saved = UserDefaults.standard.object(forKey: lcSelectedDateCacheKey) as? Date
        let base = saved ?? Date()
        self.selectedDate = base
        let comps = cal.dateComponents([.year, .month], from: base)
        self.displayedMonth = cal.date(from: comps) ?? base
        self.termYear = cal.component(.year, from: Date())
    }

    func select(_ date: Date) {
        selectedDate = date
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month], from: date)
        displayedMonth = cal.date(from: comps) ?? date
        UserDefaults.standard.set(date, forKey: lcSelectedDateCacheKey)
    }

    func shiftMonth(_ delta: Int) {
        let cal = Calendar(identifier: .gregorian)
        if let next = cal.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = next
        }
    }

    func goToday() {
        select(Date())
    }
}
