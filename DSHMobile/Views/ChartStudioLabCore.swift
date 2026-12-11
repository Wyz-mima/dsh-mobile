import Foundation
import Combine
import SwiftUI

// MARK: - 单个数据点（前缀防止顶层符号冲突）
struct ChartStudioLabDatum: Identifiable, Codable {
    var id: String
    var label: String
    var value: Double

    init(id: String = UUID().uuidString, label: String, value: Double) {
        self.id = id
        self.label = label
        self.value = value
    }
}

// MARK: - 图表类型
enum ChartStudioLabChartType: String, Codable, CaseIterable, Identifiable {
    case bar
    case line
    case area
    case pie

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bar:  return "柱状图"
        case .line: return "折线图"
        case .area: return "面积图"
        case .pie:  return "饼图"
        }
    }

    var symbol: String {
        switch self {
        case .bar:  return "chart.bar.fill"
        case .line: return "chart.xyaxis.line"
        case .area: return "chart.area"
        case .pie:  return "chart.pie.fill"
        }
    }
}

// MARK: - 配色方案（全部使用 SwiftUI 系统色，杜绝 init(hex:) 冲突）
enum ChartStudioLabPalette: String, Codable, CaseIterable, Identifiable {
    case ocean
    case sunset
    case forest
    case grape

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ocean:  return "海洋"
        case .sunset: return "落日"
        case .forest: return "森林"
        case .grape:  return "葡萄"
        }
    }

    var colors: [Color] {
        switch self {
        case .ocean:  return [.blue, .cyan, .teal, .indigo, .mint, .purple]
        case .sunset: return [.orange, .red, .pink, .yellow, .brown, .orange]
        case .forest: return [.green, .mint, .teal, .blue, .gray, .green]
        case .grape:  return [.purple, .pink, .indigo, .blue, .red, .purple]
        }
    }

    func color(at index: Int) -> Color {
        let list = colors
        guard !list.isEmpty else { return .blue }
        let safe = ((index % list.count) + list.count) % list.count
        return list[safe]
    }
}

// MARK: - Core：数据解析 + 本地持久化 + 零网络
final class ChartStudioLabCore: ObservableObject {

    /// 持久化载荷（纯 Codable，避免 NSKeyedArchiver 兼容问题）
    private struct ChartStudioLabStored: Codable {
        var csvText: String
        var chartTitle: String
        var chartTypeRaw: String
        var paletteRaw: String
        var showValues: Bool
    }

    // MARK: @Published 状态
    @Published var csvText: String = ""
    @Published var data: [ChartStudioLabDatum] = []
    @Published var chartTitle: String = "图表速览"
    @Published var chartType: ChartStudioLabChartType = .bar
    @Published var palette: ChartStudioLabPalette = .ocean
    @Published var showValues: Bool = true
    @Published var parseError: String?

    private let storeKey = "ChartStudioLabCore.state.v1"

    // MARK: 派生数据
    var maxValue: Double {
        let m = data.map(\.value).max() ?? 0
        return m > 0 ? m : 1
    }

    var totalValue: Double {
        data.reduce(0) { $0 + $1.value }
    }

    var isEmpty: Bool { data.isEmpty }

    /// 用于饼图的非负数据与合计
    var pieTotal: Double {
        data.reduce(0) { $0 + max($1.value, 0) }
    }

    // MARK: 生命周期
    init() {
        load()
    }

    // MARK: CSV 解析：逐行「标签,数值」，自动跳过表头与非法行
    func parseCurrentText() {
        let raw = csvText
        let lines = raw.split(whereSeparator: \.isNewline).map(String.init)
        var parsed: [ChartStudioLabDatum] = []

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }

            let columns = trimmed
                .split(separator: ",", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
            guard columns.count >= 2 else { continue }

            let label = columns[0]
            let valueText = columns[1].replacingOccurrences(of: " ", with: "")
            guard let value = Double(valueText), value.isFinite else { continue }

            // 提取局部 var 再追加，避免直接操作 @Published
            var datum = ChartStudioLabDatum(label: label, value: value)
            if datum.label.isEmpty { datum = ChartStudioLabDatum(label: "未命名", value: value) }
            parsed.append(datum)
        }

        var nextError: String?
        if parsed.isEmpty && !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            nextError = "未识别到有效数据。请按每行「标签,数值」输入，例如：一月,120"
        }

        data = parsed
        parseError = nextError
    }

    // MARK: 示例数据
    func loadSample() {
        var sample = "月份,销售额\n"
        sample += "一月,120\n二月,185\n三月,96\n"
        sample += "四月,240\n五月,168\n六月,212"
        csvText = sample
        chartTitle = "上半年销售概览"
        parseCurrentText()
        save()
    }

    // MARK: 清空
    func clearAll() {
        csvText = ""
        data = []
        chartTitle = ""
        parseError = nil
        save()
    }

    // MARK: 持久化写入
    func save() {
        let stored = ChartStudioLabStored(
            csvText: csvText,
            chartTitle: chartTitle,
            chartTypeRaw: chartType.rawValue,
            paletteRaw: palette.rawValue,
            showValues: showValues
        )
        guard let encoded = try? JSONEncoder().encode(stored) else { return }
        UserDefaults.standard.set(encoded, forKey: storeKey)
    }

    // MARK: 持久化读取（先解到局部 var，再逐一赋值）
    private func load() {
        guard let blob = UserDefaults.standard.data(forKey: storeKey),
              let decoded = try? JSONDecoder().decode(ChartStudioLabStored.self, from: blob)
        else {
            // 首次启动给一份可交互的演示数据，保证界面不空白
            var sample = "类别,数值\nAlpha,42\nBeta,78\nGamma,55\nDelta,91\nEpsilon,63"
            csvText = sample
            chartTitle = "图表速览"
            parseCurrentText()
            return
        }

        let nextCSV = decoded.csvText
        let nextTitle = decoded.chartTitle
        let nextType = ChartStudioLabChartType(rawValue: decoded.chartTypeRaw) ?? .bar
        let nextPalette = ChartStudioLabPalette(rawValue: decoded.paletteRaw) ?? .ocean
        let nextShow = decoded.showValues

        csvText = nextCSV
        chartTitle = nextTitle
        chartType = nextType
        palette = nextPalette
        showValues = nextShow
        parseCurrentText()
    }
}
