import Foundation
import SwiftUI
import CoreGraphics

// MARK: - 参数模型

/// 弹簧物理参数：质量、刚度、阻尼、初速度。
/// 对应二阶系统 m·x'' + c·x' + k·x = 0，位移 x 以相对量表示（初始位移固定为 1）。
struct SpringLabParameters: Codable, Equatable {
    /// 质量 m（kg 概念量），越小越轻快。
    var mass: Double
    /// 刚度 k，越大回弹越快。
    var stiffness: Double
    /// 阻尼系数 c，为 0 时无阻尼等幅振荡。
    var damping: Double
    /// 释放瞬间的初速度（归一化单位 / 秒）。
    var initialVelocity: Double

    init(mass: Double = 1.0,
         stiffness: Double = 260.0,
         damping: Double = 14.0,
         initialVelocity: Double = 0.0) {
        self.mass = max(0.2, mass)
        self.stiffness = max(1.0, stiffness)
        self.damping = max(0.0, damping)
        self.initialVelocity = initialVelocity
    }

    /// 自定义解码，兼容旧版本缺少 initialVelocity 的配置。
    enum CodingKeys: String, CodingKey {
        case mass, stiffness, damping, initialVelocity
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let m = try container.decodeIfPresent(Double.self, forKey: .mass) ?? 1.0
        let k = try container.decodeIfPresent(Double.self, forKey: .stiffness) ?? 260.0
        let c = try container.decodeIfPresent(Double.self, forKey: .damping) ?? 14.0
        let v = try container.decodeIfPresent(Double.self, forKey: .initialVelocity) ?? 0.0
        self.init(mass: m, stiffness: k, damping: c, initialVelocity: v)
    }

    /// 固有角频率 ωn = sqrt(k / m)，单位 rad/s。
    var naturalFrequency: Double {
        return sqrt(max(self.stiffness, 1.0) / max(self.mass, 0.2))
    }

    /// 阻尼比 ζ = c / (2·sqrt(k·m))。
    /// ζ < 1 欠阻尼（有过冲），ζ = 1 临界阻尼，ζ > 1 过阻尼。
    var dampingRatio: Double {
        return max(self.damping, 0.0) / (2.0 * sqrt(max(self.stiffness, 1.0) * max(self.mass, 0.2)))
    }

    /// 换算为 SwiftUI `.spring(response:dampingFraction:blendDuration:)` 的 response（秒）。
    /// response ≈ 2·sqrt(m / k)，即一个近似振荡周期。
    var swiftResponse: Double {
        return 2.0 * sqrt(max(self.mass, 0.2) / max(self.stiffness, 1.0))
    }

    /// 换算为 SwiftUI spring 的 dampingFraction，限制在 0...2 之间。
    var swiftDampingFraction: Double {
        return min(max(self.dampingRatio, 0.0), 2.0)
    }
}

// MARK: - 预设

/// 一键套用的弹簧预设，角度为"物理参数实验"，与流体玻璃/进度动画等模块不同。
enum SpringLabPreset: String, CaseIterable, Identifiable {
    case crisp = "轻快"
    case jelly = "果冻"
    case heavy = "沉重"
    case undamped = "无阻尼"

    var id: String { return self.rawValue }

    /// 预设说明文案。
    var summary: String {
        switch self {
        case .crisp: return "高刚度、接近临界阻尼，快速到位几乎不过冲"
        case .jelly: return "低阻尼欠阻尼，明显 Q 弹过冲"
        case .heavy: return "大质量低刚度，启动慢、回落沉稳"
        case .undamped: return "阻尼为零，等幅振荡永不衰减"
        }
    }

    /// 预设的具体参数。
    var parameters: SpringLabParameters {
        switch self {
        case .crisp:
            return SpringLabParameters(mass: 1.0, stiffness: 340.0, damping: 24.0, initialVelocity: 0.0)
        case .jelly:
            return SpringLabParameters(mass: 1.0, stiffness: 210.0, damping: 8.0, initialVelocity: 0.0)
        case .heavy:
            return SpringLabParameters(mass: 5.0, stiffness: 90.0, damping: 42.0, initialVelocity: 0.0)
        case .undamped:
            return SpringLabParameters(mass: 1.0, stiffness: 200.0, damping: 0.0, initialVelocity: 0.0)
        }
    }
}

/// 参数组标识，用于主参数与对比参数。
enum SpringLabSlot: Hashable {
    case primary
    case secondary
}

// MARK: - 持久化结构

/// 写入 UserDefaults 的完整配置。
struct SpringLabStore: Codable {
    var primary: SpringLabParameters
    var secondary: SpringLabParameters
    var compareEnabled: Bool

    init(primary: SpringLabParameters = SpringLabParameters(),
         secondary: SpringLabParameters = SpringLabParameters(mass: 1.0,
                                                              stiffness: 340.0,
                                                              damping: 24.0,
                                                              initialVelocity: 0.0),
         compareEnabled: Bool = false) {
        self.primary = primary
        self.secondary = secondary
        self.compareEnabled = compareEnabled
    }

    enum CodingKeys: String, CodingKey {
        case primary, secondary, compareEnabled
    }

    /// 自定义解码，兼容旧版本缺少 compareEnabled 的配置。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.primary = try container.decodeIfPresent(SpringLabParameters.self, forKey: .primary) ?? SpringLabParameters()
        let fallback = SpringLabParameters(mass: 1.0, stiffness: 340.0, damping: 24.0, initialVelocity: 0.0)
        self.secondary = try container.decodeIfPresent(SpringLabParameters.self, forKey: .secondary) ?? fallback
        self.compareEnabled = try container.decodeIfPresent(Bool.self, forKey: .compareEnabled) ?? false
    }
}

// MARK: - 曲线采样结果

/// 一条离散采样曲线及其指标。points 中 x 为归一化时间 0...1，y 为归一化位移。
struct SpringCurveResult {
    var points: [CGPoint] = []
    /// 过冲比例：首次越过平衡点后反向位移的最大值（0 表示无过冲）。
    var overshoot: Double = 0.0
    /// 进入 ±2% 误差带后不再离开的时间（秒）；nil 表示不收敛。
    var settlingTime: Double? = nil
    /// 采样总时长（秒）。
    var duration: Double = 0.0
    /// 采样区间内最大绝对位移，用于绘制缩放。
    var maxAbs: Double = 1.0
}

// MARK: - 状态管理

/// 弹簧动效实验室核心：参数管理、阻尼谐振子解析计算、曲线采样、预设与本地持久化。
class SpringLabCore: ObservableObject {
    /// 参数组 A（主）。
    @Published var primary: SpringLabParameters
    /// 参数组 B（对比）。
    @Published var secondary: SpringLabParameters
    /// 是否开启并排对比。
    @Published var compareEnabled: Bool

    private let storageKey = "SpringLab.Store.v1"
    /// 每条曲线的采样段数。
    private let sampleSegments: Int = 180

    init() {
        if let data = UserDefaults.standard.data(forKey: self.storageKey),
           let decoded = try? JSONDecoder().decode(SpringLabStore.self, from: data) {
            self.primary = decoded.primary
            self.secondary = decoded.secondary
            self.compareEnabled = decoded.compareEnabled
        } else {
            self.primary = SpringLabParameters()
            self.secondary = SpringLabPreset.crisp.parameters
            self.compareEnabled = false
        }
    }

    // MARK: 本地持久化

    /// 将当前参数写入 UserDefaults。
    func save() {
        let store = SpringLabStore(primary: self.primary,
                                   secondary: self.secondary,
                                   compareEnabled: self.compareEnabled)
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: self.storageKey)
        }
    }

    /// 导出为格式化 JSON 文本（纯本地）。
    func exportJSONString() -> String {
        let store = SpringLabStore(primary: self.primary,
                                   secondary: self.secondary,
                                   compareEnabled: self.compareEnabled)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(store) else { return "{}" }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    /// 恢复默认参数。
    func resetAll() {
        self.primary = SpringLabParameters()
        self.secondary = SpringLabPreset.crisp.parameters
        self.compareEnabled = false
        self.save()
    }

    /// 将预设套用到指定参数组。
    func apply(preset: SpringLabPreset, to slot: SpringLabSlot) {
        let value = preset.parameters
        if slot == .primary {
            self.primary = value
        } else {
            self.secondary = value
        }
        self.save()
    }

    /// 切换对比模式并持久化。
    func setCompareEnabled(_ enabled: Bool) {
        self.compareEnabled = enabled
        self.save()
    }

    /// 读取指定参数组。
    func parameters(for slot: SpringLabSlot) -> SpringLabParameters {
        return slot == .primary ? self.primary : self.secondary
    }

    // MARK: 弹簧解析计算

    /// 阻尼谐振子解析解，返回 t 秒时的归一化位移。
    /// 初始位移 x0 = 1，初速度 v0 = parameters.initialVelocity。
    func displacement(for parameters: SpringLabParameters, at t: Double) -> Double {
        let time = max(0.0, t)
        let omega = parameters.naturalFrequency
        let zeta = parameters.dampingRatio
        let x0 = 1.0
        let v0 = parameters.initialVelocity

        // 欠阻尼（含无阻尼）：x(t) = e^(-ζωt)·[x0·cos(ωd t) + (v0 + ζωx0)/ωd·sin(ωd t)]
        if zeta < 1.0 - 1e-6 {
            let omegaD = omega * sqrt(max(0.0, 1.0 - zeta * zeta))
            if omegaD < 1e-9 {
                return x0
            }
            let decay = exp(-zeta * omega * time)
            let b = (v0 + zeta * omega * x0) / omegaD
            return decay * (x0 * cos(omegaD * time) + b * sin(omegaD * time))
        }

        // 临界阻尼：x(t) = [x0 + (v0 + ωx0)t]·e^(-ωt)
        if zeta <= 1.0 + 1e-6 {
            return (x0 + (v0 + omega * x0) * time) * exp(-omega * time)
        }

        // 过阻尼：两个负实根 r1、r2，x(t) = A·e^(r1 t) + B·e^(r2 t)
        let root = sqrt(zeta * zeta - 1.0)
        let r1 = -omega * (zeta - root)
        let r2 = -omega * (zeta + root)
        let denominator = r1 - r2
        if abs(denominator) < 1e-9 {
            return (x0 + (v0 + omega * x0) * time) * exp(-omega * time)
        }
        let a = (v0 - r2 * x0) / denominator
        let b = x0 - a
        return a * exp(r1 * time) + b * exp(r2 * time)
    }

    /// 2% 误差带稳定时间近似值 t_s ≈ 4 / (ζ·ωn)。ζ≈0 时返回 nil。
    func settlingTime(for parameters: SpringLabParameters) -> Double? {
        let zeta = parameters.dampingRatio
        if zeta < 1e-3 {
            return nil
        }
        return 4.0 / (zeta * parameters.naturalFrequency)
    }

    /// 采样时长：衰减系统按稳定时间延伸，无阻尼系统固定展示约两个周期。
    func curveDuration(for parameters: SpringLabParameters) -> Double {
        if let settled = self.settlingTime(for: parameters) {
            return min(max(settled * 1.3, 0.9), 6.0)
        }
        return 2.4
    }

    /// 离散采样位移曲线，并计算过冲与稳定时间。
    func curve(for parameters: SpringLabParameters) -> SpringCurveResult {
        let duration = self.curveDuration(for: parameters)
        let step = duration / Double(self.sampleSegments)
        var points: [CGPoint] = []
        points.reserveCapacity(self.sampleSegments + 1)
        var minValue = 0.0
        var maxAbs = 1.0
        var lastOutside = 0.0

        for index in 0...self.sampleSegments {
            let t = step * Double(index)
            let x = self.displacement(for: parameters, at: t)
            let normalizedTime = duration <= 0 ? 0.0 : t / duration
            points.append(CGPoint(x: normalizedTime, y: x))
            if x < minValue {
                minValue = x
            }
            maxAbs = max(maxAbs, abs(x))
            if abs(x) > 0.02 {
                lastOutside = t
            }
        }

        // 末尾仍在误差带之外，视为未收敛。
        let settled: Double? = (lastOutside >= duration - step) ? nil : lastOutside
        let overshoot = max(0.0, -minValue)
        return SpringCurveResult(points: points,
                                 overshoot: overshoot,
                                 settlingTime: settled,
                                 duration: duration,
                                 maxAbs: maxAbs)
    }

    /// 供 UI 直接使用的 SwiftUI 弹簧动画映射（iOS 15+ 可用）。
    /// 主预览采用上面的解析式模拟以纳入初速度，此映射用于辅助视图与说明。
    func swiftUIAnimation(for parameters: SpringLabParameters) -> Animation {
        return Animation.spring(response: parameters.swiftResponse,
                                dampingFraction: parameters.swiftDampingFraction,
                                blendDuration: 0.0)
    }
}
