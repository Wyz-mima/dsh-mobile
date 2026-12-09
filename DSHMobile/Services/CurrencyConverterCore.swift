import SwiftUI
import Foundation

// MARK: - 币种信息模型（中文名与符号）
struct CurrencyConverterItem: Identifiable, Hashable {
    let code: String
    let name: String
    let symbol: String

    var id: String {
        return code
    }
}

// MARK: - 换算历史记录（本地持久化）
struct CurrencyConverterRecord: Identifiable, Codable {
    let id: UUID
    let amount: Double
    let fromCode: String
    let toCode: String
    let result: Double
    let date: Date
}

// MARK: - 常用币种对
struct CurrencyConverterPair: Identifiable {
    let id: String
    let from: String
    let to: String
}

// MARK: - 汇率网络错误（String 不遵循 Error，故使用自定义枚举）
enum CurrencyConverterError: Error {
    case invalidURL
    case badResponse
    case invalidData
}

// MARK: - 核心状态管理（ObservableObject）
final class CurrencyConverterCore: ObservableObject {

    // 内置兜底汇率：以 USD 为基准，数值表示 1 USD 可兑换的目标币种数量。
    // 联网失败时使用，保证完全离线可用。
    static let staticRates: [String: Double] = [
        "USD": 1.0,
        "CNY": 7.25,
        "EUR": 0.92,
        "JPY": 149.0,
        "GBP": 0.79,
        "HKD": 7.82,
        "AUD": 1.53,
        "CAD": 1.36,
        "SGD": 1.34,
        "KRW": 1330.0
    ]

    // 支持的币种列表
    static let currencyList: [CurrencyConverterItem] = [
        CurrencyConverterItem(code: "CNY", name: "人民币", symbol: "¥"),
        CurrencyConverterItem(code: "USD", name: "美元", symbol: "$"),
        CurrencyConverterItem(code: "EUR", name: "欧元", symbol: "€"),
        CurrencyConverterItem(code: "JPY", name: "日元", symbol: "¥"),
        CurrencyConverterItem(code: "GBP", name: "英镑", symbol: "£"),
        CurrencyConverterItem(code: "HKD", name: "港元", symbol: "HK$"),
        CurrencyConverterItem(code: "AUD", name: "澳元", symbol: "A$"),
        CurrencyConverterItem(code: "CAD", name: "加元", symbol: "C$"),
        CurrencyConverterItem(code: "SGD", name: "新加坡元", symbol: "S$"),
        CurrencyConverterItem(code: "KRW", name: "韩元", symbol: "₩")
    ]

    // 常用币种对快捷入口
    static let commonPairs: [CurrencyConverterPair] = [
        CurrencyConverterPair(id: "USD-CNY", from: "USD", to: "CNY"),
        CurrencyConverterPair(id: "CNY-USD", from: "CNY", to: "USD"),
        CurrencyConverterPair(id: "EUR-CNY", from: "EUR", to: "CNY"),
        CurrencyConverterPair(id: "HKD-CNY", from: "HKD", to: "CNY"),
        CurrencyConverterPair(id: "JPY-CNY", from: "JPY", to: "CNY"),
        CurrencyConverterPair(id: "GBP-CNY", from: "GBP", to: "CNY")
    ]

    private let historyKey = "CurrencyConverter.history.v1"

    // MARK: 对外状态
    @Published var amountText: String = "1"
    @Published var sourceCode: String = "USD"
    @Published var targetCode: String = "CNY"
    @Published private(set) var rates: [String: Double] = CurrencyConverterCore.staticRates
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var dataSourceText: String = "内置汇率（离线）"
    @Published private(set) var lastUpdateText: String = "尚未更新"
    @Published private(set) var history: [CurrencyConverterRecord] = []
    @Published var errorMessage: String? = nil

    // MARK: 生命周期
    init() {
        loadHistory()
    }

    // MARK: - 换算逻辑

    /// 以 USD 为锚点进行任意币种换算：源币金额 / 源币汇率 * 目标币汇率。
    func convert(amount: Double, from: String, to: String) -> Double {
        guard let fromRate = rates[from], let toRate = rates[to], fromRate > 0 else {
            return 0
        }
        return amount / fromRate * toRate
    }

    /// 当前输入对应的实时换算结果（随 amountText 变化自动刷新）。
    var convertedAmount: Double {
        let value = Double(amountText) ?? 0
        return convert(amount: value, from: sourceCode, to: targetCode)
    }

    /// 按币种习惯格式化金额（日元/韩元不保留小数）。
    static func formatted(_ value: Double, code: String) -> String {
        let noDecimal = (code == "JPY" || code == "KRW")
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = noDecimal ? 0 : 2
        formatter.maximumFractionDigits = noDecimal ? 0 : 2
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    static func name(for code: String) -> String {
        return currencyList.first { $0.code == code }?.name ?? code
    }

    static func symbol(for code: String) -> String {
        return currencyList.first { $0.code == code }?.symbol ?? code
    }

    /// 交换源币种与目标币种。
    func swapCurrencies() {
        let temp = sourceCode
        sourceCode = targetCode
        targetCode = temp
    }

    // MARK: - 汇率获取

    /// 联网拉取最新汇率；失败时优雅降级到内置汇率，保证离线可用。
    @MainActor
    func refreshRates() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let fetched = try await fetchRatesFromNetwork()
            rates = fetched
            dataSourceText = "实时汇率（Frankfurter）"
            lastUpdateText = CurrencyConverterCore.currentTimeText()
        } catch {
            rates = CurrencyConverterCore.staticRates
            dataSourceText = "内置汇率（离线）"
            errorMessage = "网络获取失败，已切换为内置汇率，离线仍可换算"
        }
    }

    /// 自行发起非流式 GET 请求，使用 JSONSerialization 解析 rates 字典。
    private func fetchRatesFromNetwork() async throws -> [String: Double] {
        guard let url = URL(string: "https://api.frankfurter.app/latest?from=USD") else {
            throw CurrencyConverterError.invalidURL
        }

        let (data, response) = try await URLSession.shared.data(from: url)

        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            throw CurrencyConverterError.badResponse
        }

        guard let jsonObject = try? JSONSerialization.jsonObject(with: data, options: []),
              let dict = jsonObject as? [String: Any],
              let rawRates = dict["rates"] as? [String: Any] else {
            throw CurrencyConverterError.invalidData
        }

        // 以内置汇率为底，逐项覆盖联网数据，确保列表中的币种均有汇率。
        var result = CurrencyConverterCore.staticRates
        for (code, value) in rawRates {
            if let number = value as? NSNumber {
                result[code] = number.doubleValue
            }
        }
        result["USD"] = 1.0
        return result
    }

    private static func currentTimeText() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter.string(from: Date())
    }

    // MARK: - 历史记录

    /// 将当前换算保存到历史。
    func addCurrentToHistory() {
        let value = Double(amountText) ?? 0
        let result = convert(amount: value, from: sourceCode, to: targetCode)
        let record = CurrencyConverterRecord(
            id: UUID(),
            amount: value,
            fromCode: sourceCode,
            toCode: targetCode,
            result: result,
            date: Date()
        )
        history.insert(record, at: 0)
        if history.count > 50 {
            history = Array(history.prefix(50))
        }
        saveHistory()
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    private func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let decoded = try? JSONDecoder().decode([CurrencyConverterRecord].self, from: data) else {
            return
        }
        history = decoded
    }

    private func saveHistory() {
        guard let data = try? JSONEncoder().encode(history) else {
            return
        }
        UserDefaults.standard.set(data, forKey: historyKey)
    }
}
