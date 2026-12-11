import Foundation
import SwiftUI
import UIKit
import CoreGraphics
import Combine

enum RippleCanvasTheme {
    static let count = 4
    static let names = ["深海", "熔岩", "霓虹", "月光"]
    static func name(for index: Int) -> String { names[((index % count) + count) % count] }
    static func colors(for index: Int) -> [UIColor] {
        switch ((index % count) + count) % count {
        case 1:  // 熔岩
            return [UIColor(red:1.00,green:0.42,blue:0.32,alpha:1), UIColor(red:1.00,green:0.68,blue:0.30,alpha:1),
                    UIColor(red:0.98,green:0.30,blue:0.55,alpha:1), UIColor(red:0.65,green:0.25,blue:0.85,alpha:1)]
        case 2:  // 霓虹
            return [UIColor(red:0.20,green:1.00,blue:0.72,alpha:1), UIColor(red:0.10,green:0.85,blue:0.95,alpha:1),
                    UIColor(red:0.55,green:0.95,blue:0.45,alpha:1), UIColor(red:0.95,green:1.00,blue:0.35,alpha:1)]
        case 3:  // 月光
            return [UIColor(red:0.92,green:0.94,blue:1.00,alpha:1), UIColor(red:0.70,green:0.78,blue:0.95,alpha:1),
                    UIColor(red:0.45,green:0.55,blue:0.75,alpha:1), UIColor(red:0.30,green:0.36,blue:0.52,alpha:1)]
        default:  // 深海
            return [UIColor(red:0.25,green:0.78,blue:1.00,alpha:1), UIColor(red:0.30,green:0.55,blue:1.00,alpha:1),
                    UIColor(red:0.55,green:0.40,blue:1.00,alpha:1), UIColor(red:0.85,green:0.45,blue:0.95,alpha:1)]
        }
    }
    static func swiftColors(for index: Int) -> [Color] { colors(for: index).map { Color(uiColor: $0) } }
}

struct RippleCanvasParams: Codable, Equatable {
    var waveSpeed: Double = 150
    var decay: Double = 0.85
    var lineWidth: Double = 2.2
    var maxRadius: Double = 460
    var ringCount: Int = 3
    var themeIndex: Int = 0
    var rainRate: Double = 2.0
    var collisionFadeEnabled: Bool = true
}
struct RippleCanvasRipple: Identifiable, Equatable {
    let id: UUID
    var center: CGPoint
    var birthDate: Date
    var strength: Double
    var paletteIndex: Int
}
struct RippleCanvasPreset: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var params: RippleCanvasParams
    var createdAt: Date
}

// MARK: - 状态仓库
@MainActor
final class RippleCanvasStore: ObservableObject {
    @Published private(set) var ripples: [RippleCanvasRipple] = []
    @Published var params = RippleCanvasParams()
    @Published private(set) var presets: [RippleCanvasPreset] = []
    @Published var isPaused = false
    @Published var rainEnabled = false
    @Published var isLongPressing = false
    @Published var statusMessage: String?
    var canvasSize: CGSize = .zero
    private var rainCancellable: AnyCancellable?
    private var statusCancellable: AnyCancellable?
    private var timeOffset: TimeInterval = 0
    private var pauseStartDate: Date?
    private var frozenDate: Date?
    private var isDragging = false
    private var dragDidAdd = false
    private var lastDragPoint: CGPoint = .zero
    private var lastDragAddDate: Date = .distantPast
    private var lastTapDate: Date = .distantPast
    private var suppressNextDragEnd = false
    private let defaults = UserDefaults.standard
    private let presetsKey = "RippleCanvas.presets.v1"
    init() { loadPresets() }
    private func effectiveDate(_ date: Date) -> Date {
        if let frozen = frozenDate { return frozen }
        return date.addingTimeInterval(-timeOffset)
    }

    // MARK: 涟漪增删
    func addRipple(at point: CGPoint, strength: Double = 1.0) {
        let count = max(1, RippleCanvasTheme.colors(for: params.themeIndex).count)
        ripples.append(RippleCanvasRipple(
            id: UUID(), center: point, birthDate: effectiveDate(Date()),
            strength: min(1.4, max(0.4, strength)), paletteIndex: ripples.count % count
        ))
        prune()
    }
    func clearAll() {
        ripples.removeAll()
        showStatus("画布已清空")
    }
    private func prune() {
        let now = effectiveDate(Date())
        let lifetime = params.maxRadius / max(1, params.waveSpeed) + 0.6
        ripples.removeAll { now.timeIntervalSince($0.birthDate) > lifetime }
    }

    // MARK: 手势
    func handleDragChange(at point: CGPoint) {
        guard !isLongPressing else { return }
        if !isDragging {
            isDragging = true; dragDidAdd = false; lastDragPoint = point
            return
        }
        let now = Date()
        let distance = hypot(Double(point.x - lastDragPoint.x), Double(point.y - lastDragPoint.y))
        if distance >= 26, now.timeIntervalSince(lastDragAddDate) >= 0.03 {
            addRipple(at: point, strength: 0.85)
            lastDragPoint = point; lastDragAddDate = now; dragDidAdd = true
        }
    }
    func handleDragEnd(at point: CGPoint, translation: CGPoint) {
        isDragging = false
        if suppressNextDragEnd {
            suppressNextDragEnd = false; dragDidAdd = false
            return
        }
        guard !isLongPressing else { dragDidAdd = false; return }
        if dragDidAdd { dragDidAdd = false; return }
        if hypot(Double(translation.width), Double(translation.height)) >= 12 { return }
        let now = Date()
        if now.timeIntervalSince(lastTapDate) < 0.32 {
            clearAll(); lastTapDate = .distantPast
        } else {
            addRipple(at: point); lastTapDate = now
        }
    }
    func togglePauseFromLongPress() {
        suppressNextDragEnd = true
        togglePause()
    }
    func togglePause() {
        if isPaused {
            if let start = pauseStartDate { timeOffset += Date().timeIntervalSince(start) }
            pauseStartDate = nil; frozenDate = nil; isPaused = false
            showStatus("动画已恢复")
        } else {
            let start = Date()
            pauseStartDate = start; frozenDate = start.addingTimeInterval(-timeOffset); isPaused = true
            showStatus("动画已暂停")
        }
    }

    // MARK: 雨滴模式
    func setRain(_ enabled: Bool) {
        rainEnabled = enabled
        if enabled {
            startRainTimer(); showStatus("雨滴模式已开启")
        } else {
            rainCancellable?.cancel(); rainCancellable = nil; showStatus("雨滴模式已关闭")
        }
    }
    private func startRainTimer() {
        rainCancellable?.cancel()
        rainCancellable = Timer.publish(every: 0.05, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self, self.rainEnabled, !self.isPaused else { return }
                if Double.random(in: 0...1) < min(1.0, self.params.rainRate * 0.05) {
                    self.dropRandomRipple()
                }
            }
    }
    private func dropRandomRipple() {
        let inset: CGFloat = 36
        let x = CGFloat.random(in: inset...max(inset + 1, max(1, canvasSize.width) - inset))
        let y = CGFloat.random(in: inset...max(inset + 1, max(1, canvasSize.height) - inset))
        addRipple(at: CGPoint(x: x, y: y), strength: Double.random(in: 0.6...1.2))
    }

    // MARK: 渲染（纯函数，由 TimelineView 的 date 驱动）
    func render(in context: GraphicsContext, size: CGSize, date: Date) {
        _ = size
        let now = effectiveDate(date), p = params
        let palette = RippleCanvasTheme.swiftColors(for: p.themeIndex)
        let speed = CGFloat(p.waveSpeed), maxR = CGFloat(p.maxRadius)
        let lineW = CGFloat(max(0.4, p.lineWidth)), decay = max(0, p.decay)
        let ringCount = max(1, p.ringCount)
        for ripple in ripples {
            let age = now.timeIntervalSince(ripple.birthDate)
            guard age >= 0 else { continue }
            let radius = speed * CGFloat(age) * CGFloat(ripple.strength)
            guard radius > 0, radius <= maxR else { continue }
            var alpha = CGFloat(exp(-decay * age)) * max(0, 1 - radius / maxR)
            alpha *= min(1.4, CGFloat(ripple.strength))
            if p.collisionFadeEnabled { alpha *= collisionFactor(for: ripple, radius: radius, now: now) }
            alpha = min(1, max(0, alpha))
            guard alpha > 0.01 else { continue }
            let color = palette[ripple.paletteIndex % palette.count]
            for i in 0..<ringCount {
                let r = radius - CGFloat(i) * (lineW * 2.4)
                guard r > 1 else { continue }
                let ringAlpha = alpha * (1 - CGFloat(i) / CGFloat(ringCount + 1))
                let rect = CGRect(x: ripple.center.x - r, y: ripple.center.y - r, width: r * 2, height: r * 2)
                context.stroke(Circle().path(in: rect), with: .color(color.opacity(ringAlpha)), lineWidth: lineW)
            }
        }
    }
    private func collisionFactor(for ripple: RippleCanvasRipple, radius: CGFloat, now: Date) -> CGFloat {
        var factor: CGFloat = 1
        let speed = CGFloat(params.waveSpeed)
        for other in ripples where other.id != ripple.id {
            let age = now.timeIntervalSince(other.birthDate)
            guard age >= 0 else { continue }
            let r2 = speed * CGFloat(age) * CGFloat(other.strength)
            guard r2 > 1 else { continue }
            let d = CGFloat(hypot(Double(ripple.center.x - other.center.x), Double(ripple.center.y - other.center.y)))
            guard d > abs(radius - r2), d < radius + r2 else { continue }
            factor *= 1 - 0.35 * (1 - min(1, abs(d - radius) / max(1, radius)))
            if factor < 0.15 { break }
        }
        return max(0.12, factor)
    }

    // MARK: 预设持久化
    func savePreset(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let preset = RippleCanvasPreset(id: UUID(),
                                        name: trimmed.isEmpty ? "预设 \(presets.count + 1)" : trimmed,
                                        params: params, createdAt: Date())
        presets.append(preset)
        persistPresets()
        showStatus("已保存预设「\(preset.name)」")
    }
    func applyPreset(_ preset: RippleCanvasPreset) {
        params = preset.params
        showStatus("已应用预设「\(preset.name)」")
    }
    func deletePreset(id: UUID) {
        presets.removeAll { $0.id == id }
        persistPresets()
        showStatus("预设已删除")
    }
    private func loadPresets() {
        guard let data = defaults.data(forKey: presetsKey),
              let decoded = try? JSONDecoder().decode([RippleCanvasPreset].self, from: data) else { return }
        presets = decoded
    }
    private func persistPresets() {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        defaults.set(data, forKey: presetsKey)
    }
    func showStatus(_ message: String) {
        statusMessage = message
        statusCancellable?.cancel()
        statusCancellable = Timer.publish(every: 2.2, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.statusMessage = nil
                self?.statusCancellable?.cancel()
                self?.statusCancellable = nil
            }
    }

    // MARK: 导出图片（@MainActor）
    func exportImage(size: CGSize = CGSize(width: 1200, height: 1200)) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let p = params, palette = RippleCanvasTheme.colors(for: p.themeIndex)
        let now = effectiveDate(Date())
        let sx = size.width / max(1, canvasSize.width), sy = size.height / max(1, canvasSize.height)
        return renderer.image { ctx in
            let c = ctx.cgContext
            UIColor(red: 0.04, green: 0.05, blue: 0.09, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            for ripple in ripples {
                let age = now.timeIntervalSince(ripple.birthDate)
                guard age >= 0 else { continue }
                let radius = p.waveSpeed * age * ripple.strength
                guard radius > 0, radius <= p.maxRadius else { continue }
                var alpha = exp(-max(0, p.decay) * age) * max(0, 1 - radius / max(1, p.maxRadius))
                alpha *= min(1.4, ripple.strength)
                if p.collisionFadeEnabled {
                    alpha *= Double(collisionFactor(for: ripple, radius: CGFloat(radius), now: now))
                }
                alpha = min(1, max(0, alpha))
                guard alpha > 0.01 else { continue }
                let color = palette[ripple.paletteIndex % palette.count]
                let ringCount = max(1, p.ringCount)
                for i in 0..<ringCount {
                    let r = radius - Double(i) * (max(0.4, p.lineWidth) * 2.4)
                    guard r > 1 else { continue }
                    let ringAlpha = min(1, max(0, alpha * (1 - Double(i) / Double(ringCount + 1))))
                    let rect = CGRect(x: (ripple.center.x - CGFloat(r)) * sx,
                                      y: (ripple.center.y - CGFloat(r)) * sy,
                                      width: CGFloat(r) * 2 * sx, height: CGFloat(r) * 2 * sy)
                    c.setStrokeColor(color.withAlphaComponent(CGFloat(ringAlpha)).cgColor)
                    c.setLineWidth(CGFloat(max(0.4, p.lineWidth)) * min(sx, sy))
                    c.strokeEllipse(in: rect)
                }
            }
        }
    }
}