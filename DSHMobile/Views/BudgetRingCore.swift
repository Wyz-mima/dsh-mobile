//
//  BudgetRingCore.swift
//  DSHMobile
//
//  预算环形仪表的数据模型 + 纯几何工具。
//  - 不 import Charts，不依赖 iOS 26 API，仅 SwiftUI Shape/Path + Foundation。
//  - 无副作用、无 MainActor 隔离，供 BudgetRingView.swift 直接复用。
//  Swift 5.9 / iOS 17+。新增文件，未修改工程原文件。
//

import Foundation
import SwiftUI

// MARK: - 数据模型

/// 一圈中的一段。多环堆叠时，一段代表一个模型的费用占比。
/// 只声明 Identifiable，不声明 Hashable：SwiftUI 的 Color 不保证跨版本 Hashable 合成稳定。
struct BudgetRingSegment: Identifiable {
    let id: String          // 稳定标识：模型名
    var value: Double       // 权重：费用（无单价时退化为 token）
    var color: Color        // 由调用方按主题色板分配
}

/// 已经排好角度的一段，供 ForEach 直接绘制。
struct BudgetRingSlice: Identifiable {
    let id: String
    var start: Double       // 角度（度），-90 表示 12 点方向
    var end: Double
    var color: Color
}

/// 同心环中的一整圈指标。
/// fraction == nil 表示「无限额」，此时只画暗色轨道，不给进度语义。
struct BudgetRingMetric: Identifiable {
    let id: String
    var title: String
    var valueText: String
    var limitText: String
    var fraction: Double?
    var isOverLimit: Bool
    var segments: [BudgetRingSegment]   // 空数组 = 单色环
    var tint: Color
}

// MARK: - 纯几何

enum BudgetRingGeometry {
    /// 把多段权重映射为一段起止角度（顺时针，从 -90° 开始）。
    /// - Parameters:
    ///   - segments: 待堆叠的段；权重取 max(value, 0)
    ///   - fraction: 整圈进度 0...1，内部 clamp；> 1 的溢出量不绘制
    /// - Returns: 已排好角度的段；权重全为 0 或 fraction 为 0 时返回空数组
    static func slices(segments: [BudgetRingSegment], fraction: Double) -> [BudgetRingSlice] {
        let f = min(max(fraction, 0), 1)
        let total = segments.reduce(0) { $0 + max($1.value, 0) }
        guard total > 0, f > 0 else { return [] }

        let sweep = 360.0 * f
        var cursor = -90.0
        var result: [BudgetRingSlice] = []
        for seg in segments {
            let span = sweep * max(seg.value, 0) / total
            guard span > 0.01 else { continue }
            result.append(BudgetRingSlice(id: seg.id, start: cursor, end: cursor + span, color: seg.color))
            cursor += span
        }
        return result
    }
}

// MARK: - 弧段 Shape

/// 单段圆弧。配合 `.trim(from:to:)` 与 `withAnimation` 实现「填充生长」动画。
/// 注意：Shape 的 trim 必须在 stroke 之前调用（stroke 返回 View，View 没有 trim）。
struct BudgetRingArc: Shape {
    var startAngle: Angle
    var endAngle: Angle
    var lineWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = min(rect.width, rect.height) / 2 - lineWidth / 2
        guard radius > 0 else { return path }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        path.addArc(center: center,
                    radius: radius,
                    startAngle: startAngle,
                    endAngle: endAngle,
                    clockwise: false)
        return path
    }
}

// MARK: - 格式化

enum BudgetRingFormat {
    static func money(_ value: Double) -> String {
        String(format: "%.4f", max(0, value))
    }

    static func percent(_ fraction: Double?) -> String {
        guard let f = fraction else { return "不限" }
        return String(format: "%.0f%%", min(max(f, 0), 1) * 100)
    }
}
