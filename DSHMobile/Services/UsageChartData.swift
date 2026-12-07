//
//  UsageChartData.swift
//  DSHMobile
//
//  数据可视化共享类型：图表点、按天/按模型聚合结果、主题色板。
//  纯 Foundation + SwiftUI，不 import Charts，便于数据层与兜底视图复用。
//  Swift 5.9 / iOS 17+。新增文件，未修改工程原文件。
//

import Foundation
import SwiftUI

/// 通用图表点：Markdown 表格转图表、兜底自绘图表都用它。
struct UsageDatum: Identifiable, Hashable {
    let id: UUID
    var label: String
    var value: Double
    var series: String

    init(label: String, value: Double, series: String = "") {
        self.id = UUID()
        self.label = label
        self.value = value
        self.series = series
    }
}

/// 某一天的输入/输出 token 与估算费用。
struct DailyUsagePoint: Identifiable, Hashable {
    var dayKey: String          // yyyy-MM-dd，字典序 == 时间序
    var label: String           // MM/dd，X 轴短标签
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var cost: Double = 0
    var requests: Int = 0

    var id: String { dayKey }
    var totalTokens: Int { inputTokens + outputTokens }
}

/// 饼图的一个扇区：按模型聚合的 token 用量。
struct ModelUsageSlice: Identifiable, Hashable {
    var model: String
    var tokens: Int = 0
    var cost: Double = 0

    var id: String { model }
}

/// 主题色板：与 AppTheme 联动，折线/柱/扇区统一取色。
/// 依赖工程已有的 AppTheme（Services/ThemeService.swift）。
enum UsageChartPalette {
    static func colors(for theme: AppTheme) -> [Color] {
        [theme.accent, theme.glowB, theme.glowA, .teal, .indigo, .pink, .yellow, .mint]
    }
}
