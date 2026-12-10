import Foundation
import Combine

// MARK: - 城市模型
struct WorldCity: Identifiable, Codable, Hashable {
    let id: UUID
    let name: String
    let region: String
    let identifier: String
    var isFavorite: Bool

    init(id: UUID = UUID(),
         name: String,
         region: String,
         identifier: String,
         isFavorite: Bool = false) {
        self.id = id
        self.name = name
        self.region = region
        self.identifier = identifier
        self.isFavorite = isFavorite
    }

    var timeZone: TimeZone {
        TimeZone(identifier: identifier) ?? TimeZone.current
    }
}

// MARK: - 世界时钟核心
final class WorldClockCore: ObservableObject {
    @Published var cities: [WorldCity] = []
    @Published var currentDate: Date = Date()
    @Published var onlyFavorites: Bool = false

    private let citiesKey = "dshmobile_worldclock_cities_v1"
    private let initKey = "dshmobile_worldclock_initialized_v1"

    // MARK: 内置城市目录
    static let catalog: [WorldCity] = [
        WorldCity(name: "北京", region: "中国", identifier: "Asia/Shanghai"),
        WorldCity(name: "东京", region: "日本", identifier: "Asia/Tokyo"),
        WorldCity(name: "纽约", region: "美国", identifier: "America/New_York"),
        WorldCity(name: "伦敦", region: "英国", identifier: "Europe/London"),
        WorldCity(name: "巴黎", region: "法国", identifier: "Europe/Paris"),
        WorldCity(name: "悉尼", region: "澳大利亚", identifier: "Australia/Sydney"),
        WorldCity(name: "迪拜", region: "阿联酋", identifier: "Asia/Dubai"),
        WorldCity(name: "洛杉矶", region: "美国", identifier: "America/Los_Angeles"),
        WorldCity(name: "首尔", region: "韩国", identifier: "Asia/Seoul"),
        WorldCity(name: "新加坡", region: "新加坡", identifier: "Asia/Singapore"),
        WorldCity(name: "香港", region: "中国", identifier: "Asia/Hong_Kong"),
        WorldCity(name: "曼谷", region: "泰国", identifier: "Asia/Bangkok"),
        WorldCity(name: "孟买", region: "印度", identifier: "Asia/Kolkata"),
        WorldCity(name: "雅加达", region: "印度尼西亚", identifier: "Asia/Jakarta"),
        WorldCity(name: "马尼拉", region: "菲律宾", identifier: "Asia/Manila"),
        WorldCity(name: "莫斯科", region: "俄罗斯", identifier: "Europe/Moscow"),
        WorldCity(name: "柏林", region: "德国", identifier: "Europe/Berlin"),
        WorldCity(name: "罗马", region: "意大利", identifier: "Europe/Rome"),
        WorldCity(name: "马德里", region: "西班牙", identifier: "Europe/Madrid"),
        WorldCity(name: "开罗", region: "埃及", identifier: "Africa/Cairo"),
        WorldCity(name: "圣保罗", region: "巴西", identifier: "America/Sao_Paulo"),
        WorldCity(name: "芝加哥", region: "美国", identifier: "America/Chicago"),
        WorldCity(name: "多伦多", region: "加拿大", identifier: "America/Toronto"),
        WorldCity(name: "温哥华", region: "加拿大", identifier: "America/Vancouver"),
        WorldCity(name: "奥克兰", region: "新西兰", identifier: "Pacific/Auckland"),
        WorldCity(name: "檀香山", region: "美国", identifier: "Pacific/Honolulu")
    ]

    static func defaultCities() -> [WorldCity] {
        let ids = ["Asia/Shanghai", "Asia/Tokyo", "Europe/London",
                   "America/New_York", "Australia/Sydney", "Asia/Dubai"]
        return ids.compactMap { id in catalog.first { $0.identifier == id } }
    }

    init() {
        loadCities()
        if !UserDefaults.standard.bool(forKey: initKey) {
            cities = WorldClockCore.defaultCities()
            UserDefaults.standard.set(true, forKey: initKey)
            saveCities()
        }
    }

    // MARK: 刷新
    func refresh() {
        currentDate = Date()
    }

    // MARK: 可见城市
    var visibleCities: [WorldCity] {
        onlyFavorites ? cities.filter { $0.isFavorite } : cities
    }

    // MARK: 城市管理
    func addCity(_ city: WorldCity) {
        guard !cities.contains(where: { $0.identifier == city.identifier }) else { return }
        cities.append(city)
        saveCities()
    }

    func removeCity(_ city: WorldCity) {
        guard let idx = cities.firstIndex(where: { $0.id == city.id }) else { return }
        cities.remove(at: idx)
        saveCities()
    }

    func removeVisible(at offsets: IndexSet) {
        let list = visibleCities
        let ids = offsets.compactMap { list.indices.contains($0) ? list[$0].id : nil }
        guard !ids.isEmpty else { return }
        cities.removeAll { ids.contains($0.id) }
        saveCities()
    }

    func moveCities(from source: IndexSet, to destination: Int) {
        cities.move(fromOffsets: source, toOffset: destination)
        saveCities()
    }

    func toggleFavorite(_ city: WorldCity) {
        guard let idx = cities.firstIndex(where: { $0.id == city.id }) else { return }
        cities[idx].isFavorite.toggle()
        saveCities()
    }

    func resetDefaults() {
        cities = WorldClockCore.defaultCities()
        onlyFavorites = false
        saveCities()
    }

    // MARK: 搜索（排除已添加）
    func searchResults(for text: String) -> [WorldCity] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let added = Set(cities.map { $0.identifier })
        let source = WorldClockCore.catalog.filter { !added.contains($0.identifier) }
        guard !query.isEmpty else { return source }
        return source.filter { city in
            city.name.localizedCaseInsensitiveContains(query)
                || city.region.localizedCaseInsensitiveContains(query)
                || city.identifier.localizedCaseInsensitiveContains(query)
        }
    }

    // MARK: 时间显示
    func timeString(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    func dateString(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        return formatter.string(from: date)
    }

    func shortTimeString(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    // MARK: 时差
    func offsetText(_ date: Date, timeZone: TimeZone) -> String {
        let delta = (timeZone.secondsFromGMT(for: date)
            - TimeZone.current.secondsFromGMT(for: date)) / 3600
        if delta == 0 { return "与本地相同" }
        return delta > 0 ? "+\(delta) 小时" : "\(delta) 小时"
    }

    // MARK: 昼夜判断
    func isDaytime(_ date: Date, timeZone: TimeZone) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let hour = calendar.component(.hour, from: date)
        return hour >= 6 && hour < 18
    }

    // MARK: 时区换算
    // 把 wallTime 的「时:分」按源时区解释为当地时刻，返回对应的绝对时间点；
    // 再用目标时区格式化该时间点，即得到换算后的当地时间。
    func convert(_ wallTime: Date, from sourceID: String, to targetID: String) -> Date? {
        guard let sourceZone = TimeZone(identifier: sourceID),
              TimeZone(identifier: targetID) != nil else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = sourceZone

        let parts = calendar.dateComponents([.hour, .minute], from: wallTime)
        var components = calendar.dateComponents([.year, .month, .day], from: Date())
        components.hour = parts.hour
        components.minute = parts.minute
        components.second = 0
        return calendar.date(from: components)
    }

    // MARK: 持久化
    private func saveCities() {
        guard let data = try? JSONEncoder().encode(cities) else { return }
        UserDefaults.standard.set(data, forKey: citiesKey)
    }

    private func loadCities() {
        guard let data = UserDefaults.standard.data(forKey: citiesKey),
              let list = try? JSONDecoder().decode([WorldCity].self, from: data) else {
            cities = []
            return
        }
        cities = list
    }
}
