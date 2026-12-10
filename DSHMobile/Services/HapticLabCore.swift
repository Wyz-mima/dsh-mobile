import Foundation
import CoreHaptics
import UIKit

// MARK: - 数据模型

/// 单个触感事件：瞬态（点击感）或持续（震动感）
struct HapticEvent: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case transient
        case continuous

        var id: String { rawValue }

        var title: String {
            switch self {
            case .transient: return "瞬态"
            case .continuous: return "持续"
            }
        }
    }

    var id: UUID = UUID()
    var kind: Kind = .transient
    var time: Double = 0          // 相对起始时间（秒）
    var intensity: Float = 0.8    // 强度 0...1
    var sharpness: Float = 0.5    // 锐度 0...1
    var duration: Double = 0.1    // 持续事件时长（秒）

    /// 事件结束时刻，用于计算总时长与时间轴宽度
    var endTime: Double {
        time + (kind == .continuous ? max(duration, 0.05) : 0.08)
    }
}

/// 一套触感模式（内置预设或用户自定义）
struct HapticMode: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var summary: String
    var events: [HapticEvent]
    var isCustom: Bool = false

    var duration: Double {
        (events.map { $0.endTime }.max() ?? 0).rounded()
    }
}

// MARK: - 核心逻辑

final class HapticLabCore: ObservableObject {
    @Published var presets: [HapticMode] = []
    @Published var customModes: [HapticMode] = []
    @Published var statusMessage: String = "准备就绪，点按预设即可体验"
    @Published var isPlaying: Bool = false

    private let storageKey = "haptic_lab_custom_modes_v1"
    private let defaults = UserDefaults.standard
    private var engine: CHHapticEngine?

    init() {
        presets = HapticLabCore.builtInPresets()
        customModes = HapticLabCore.loadCustom()
    }

    // MARK: 播放

    func play(mode: HapticMode) {
        play(events: mode.events)
        statusMessage = "已播放「\(mode.name)」· 约 \(Int(mode.duration)) 秒"
    }

    func play(events: [HapticEvent]) {
        let valid = events.filter { $0.intensity > 0 }
        guard !valid.isEmpty else {
            statusMessage = "没有可播放的事件，请先添加"
            return
        }

        let total = (valid.map { $0.endTime }.max() ?? 0) + 0.15
        isPlaying = true
        DispatchQueue.main.asyncAfter(deadline: .now() + total) { [weak self] in
            self?.isPlaying = false
        }

        // 模拟器 / 不支持触感的设备：直接降级
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            fallbackPlay(valid)
            statusMessage = "设备不支持 CoreHaptics，已用系统触感模拟"
            return
        }

        do {
            if engine == nil {
                let newEngine = try CHHapticEngine()
                newEngine.stoppedHandler = { [weak self] _ in self?.engine = nil }
                newEngine.resetHandler = { [weak self] in self?.engine = nil }
                engine = newEngine
            }
            try engine?.start()

            let coreEvents = valid.map { makeEvent($0) }
            let pattern = try CHHapticPattern(events: coreEvents, parameters: [])
            let player = try engine?.makePlayer(with: pattern)
            try player?.start(atTime: 0)
            statusMessage = "CoreHaptics 已播放 · \(valid.count) 个事件"
        } catch {
            // 引擎启动 / 构造失败：优雅降级，绝不崩溃
            fallbackPlay(valid)
            statusMessage = "引擎启动失败，已降级为系统触感"
        }
    }

    /// 使用最简单、稳定的 CHHapticEvent 构造方式
    private func makeEvent(_ event: HapticEvent) -> CHHapticEvent {
        let intensity = CHHapticEventParameter(parameterID: .hapticIntensity, value: event.intensity)
        let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: event.sharpness)
        switch event.kind {
        case .transient:
            return CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [intensity, sharpness],
                relativeTime: event.time,
                duration: 0
            )
        case .continuous:
            return CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [intensity, sharpness],
                relativeTime: event.time,
                duration: max(event.duration, 0.05)
            )
        }
    }

    /// UIKit 反馈生成器降级方案
    private func fallbackPlay(_ events: [HapticEvent]) {
        for event in events {
            DispatchQueue.main.asyncAfter(deadline: .now() + max(event.time, 0)) {
                switch event.kind {
                case .transient:
                    let generator = UIImpactFeedbackGenerator(
                        style: event.intensity > 0.6 ? .heavy : .light
                    )
                    generator.prepare()
                    generator.impactOccurred(intensity: CGFloat(event.intensity))
                case .continuous:
                    let generator = UINotificationFeedbackGenerator()
                    generator.prepare()
                    generator.notificationOccurred(event.sharpness > 0.5 ? .warning : .success)
                }
            }
        }
    }

    // MARK: 持久化与导出

    func saveCustom(name: String, events: [HapticEvent]) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let mode = HapticMode(
            name: trimmed.isEmpty ? "未命名模式" : trimmed,
            summary: "自定义 · \(events.count) 个事件",
            events: events,
            isCustom: true
        )
        customModes.append(mode)
        persist()
        statusMessage = "已保存「\(mode.name)」到本机"
    }

    func deleteCustom(id: UUID) {
        customModes.removeAll { $0.id == id }
        persist()
        statusMessage = "已删除自定义模式"
    }

    func exportJSON(_ mode: HapticMode) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(mode),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(customModes)
            defaults.set(data, forKey: storageKey)
        } catch {
            statusMessage = "本地保存失败：\(error.localizedDescription)"
        }
    }

    private static func loadCustom() -> [HapticMode] {
        guard let data = UserDefaults.standard.data(forKey: "haptic_lab_custom_modes_v1") else {
            return []
        }
        return (try? JSONDecoder().decode([HapticMode].self, from: data)) ?? []
    }

    // MARK: 内置预设

    private static func event(_ kind: HapticEvent.Kind, _ time: Double,
                              _ intensity: Float, _ sharpness: Float,
                              _ duration: Double = 0.1) -> HapticEvent {
        HapticEvent(kind: kind, time: time, intensity: intensity,
                    sharpness: sharpness, duration: duration)
    }

    private static func builtInPresets() -> [HapticMode] {
        [
            HapticMode(
                name: "心跳", summary: "两快一停的双击节奏",
                events: [
                    event(.transient, 0, 0.9, 0.35),
                    event(.transient, 0.22, 0.55, 0.3),
                    event(.transient, 0.85, 0.9, 0.35),
                    event(.transient, 1.07, 0.55, 0.3)
                ]
            ),
            HapticMode(
                name: "成功", summary: "逐级增强的三连击",
                events: [
                    event(.transient, 0, 0.5, 0.6),
                    event(.transient, 0.13, 0.75, 0.7),
                    event(.transient, 0.28, 1.0, 0.85)
                ]
            ),
            HapticMode(
                name: "警告", summary: "持续震动加一记重击",
                events: [
                    event(.continuous, 0, 0.85, 0.9, 0.38),
                    event(.transient, 0.55, 0.95, 0.95)
                ]
            ),
            HapticMode(
                name: "雨滴", summary: "疏密不一的轻触",
                events: [
                    event(.transient, 0, 0.35, 0.9),
                    event(.transient, 0.19, 0.5, 0.95),
                    event(.transient, 0.34, 0.28, 0.85),
                    event(.transient, 0.56, 0.45, 0.9),
                    event(.transient, 0.78, 0.3, 0.95),
                    event(.transient, 1.0, 0.4, 0.9)
                ]
            ),
            HapticMode(
                name: "打字机", summary: "清脆均匀的连续敲击",
                events: (0..<6).map { i in
                    event(.transient, Double(i) * 0.11,
                          i % 2 == 0 ? 0.85 : 0.6, 0.95)
                }
            )
        ]
    }
}
