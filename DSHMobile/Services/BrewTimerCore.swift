import Foundation
import SwiftUI
import UIKit
import AVFoundation

// 深色咖啡主题（Color(uiColor:)，无全局扩展）
enum BrewTimerTheme {
    static let canvas = Color(uiColor: UIColor(red: 0.09, green: 0.06, blue: 0.05, alpha: 1))
    static let surface = Color(uiColor: UIColor(red: 0.16, green: 0.11, blue: 0.09, alpha: 1))
    static let surfaceLight = Color(uiColor: UIColor(red: 0.23, green: 0.16, blue: 0.13, alpha: 1))
    static let crema = Color(uiColor: UIColor(red: 0.86, green: 0.58, blue: 0.27, alpha: 1))
    static let cremaDim = Color(uiColor: UIColor(red: 0.46, green: 0.32, blue: 0.18, alpha: 1))
    static let ink = Color(uiColor: UIColor(red: 0.97, green: 0.93, blue: 0.88, alpha: 1))
    static let inkSoft = Color(uiColor: UIColor(red: 0.68, green: 0.60, blue: 0.54, alpha: 1))
    static let track = Color(uiColor: UIColor(red: 0.29, green: 0.22, blue: 0.18, alpha: 1))
    static let mint = Color(uiColor: UIColor(red: 0.42, green: 0.74, blue: 0.64, alpha: 1))
    static let danger = Color(uiColor: UIColor(red: 0.87, green: 0.38, blue: 0.33, alpha: 1))
}

// MARK: - 模型
struct BrewTimerStage: Identifiable, Codable, Hashable {
    var id: UUID
    var time: Int
    var water: Int
    var note: String
    init(id: UUID = UUID(), time: Int, water: Int, note: String) { self.id = id; self.time = time; self.water = water; self.note = note }
}

struct BrewTimerPlan: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var coffee: Double
    var water: Int
    var temperature: Int
    var duration: Int
    var stages: [BrewTimerStage]
    var isCustom: Bool
    init(id: UUID = UUID(), name: String, coffee: Double, water: Int, temperature: Int, duration: Int, stages: [BrewTimerStage], isCustom: Bool = false) {
        self.id = id; self.name = name; self.coffee = coffee; self.water = water
        self.temperature = temperature; self.duration = duration; self.stages = stages; self.isCustom = isCustom
    }
}

struct BrewTimerRecord: Identifiable, Codable, Hashable {
    var id: UUID
    var date: Date
    var planName: String
    var coffee: Double
    var water: Int
    var actualDuration: Int
    var rating: Int
    var note: String
    init(id: UUID = UUID(), date: Date = Date(), planName: String, coffee: Double, water: Int, actualDuration: Int, rating: Int, note: String) {
        self.id = id; self.date = date; self.planName = planName; self.coffee = coffee; self.water = water
        self.actualDuration = actualDuration; self.rating = rating; self.note = note
    }
}

enum BrewTimerStatus: String, Codable { case idle, running, paused, finished }

enum BrewTimerRatio: Double, CaseIterable, Identifiable {
    case fifteen = 15, sixteen = 16, seventeen = 17
    var id: Double { rawValue }
    var label: String { "1:\(Int(rawValue))" }
}

// MARK: - 提示音：AVAudioEngine 合成，无需资源文件
final class BrewTimerSound: @unchecked Sendable {
    static let shared = BrewTimerSound()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let beep: AVAudioPCMBuffer?

    private init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)
        engine.attach(player)
        if let format { engine.connect(player, to: engine.mainMixerNode, format: format) }
        beep = format.flatMap { Self.makeBeep(format: $0) }
        try? engine.start()
    }

    func play() {
        guard let beep else { return }
        if !engine.isRunning { try? engine.start() }
        player.stop()
        player.scheduleBuffer(beep, at: nil, options: [], completionHandler: nil)
        player.play()
    }

    private static func makeBeep(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let frames = AVAudioFrameCount(rate * 0.12)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channels = buffer.floatChannelData else { return nil }
        let samples = channels[0]
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            let envelope = min(1.0, t / 0.008) * exp(-t * 20.0)
            samples[i] = Float(sin(2.0 * Double.pi * 880.0 * t) * envelope * 0.45)
        }
        return buffer
    }
}

// MARK: - 状态与持久化
@MainActor
final class BrewTimerStore: ObservableObject {
    @Published var plans: [BrewTimerPlan]
    @Published var records: [BrewTimerRecord]
    @Published var selectedPlanID: UUID
    @Published var ratio: BrewTimerRatio
    @Published private(set) var status: BrewTimerStatus = .idle
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var currentStageIndex: Int = 0
    private var timerTask: Task<Void, Never>?

    private enum Key {
        static let plans = "brewTimer.plans.v1"
        static let records = "brewTimer.records.v1"
        static let selected = "brewTimer.selected.v1"
        static let ratio = "brewTimer.ratio.v1"
    }

    init() {
        let defaults = UserDefaults.standard
        let loadedPlans: [BrewTimerPlan]
        if let data = defaults.data(forKey: Key.plans),
           let decoded = try? JSONDecoder().decode([BrewTimerPlan].self, from: data), !decoded.isEmpty {
            loadedPlans = decoded
        } else { loadedPlans = Self.factoryPlans }
        plans = loadedPlans
        if let data = defaults.data(forKey: Key.records),
           let decoded = try? JSONDecoder().decode([BrewTimerRecord].self, from: data) {
            records = decoded
        } else { records = [] }
        if let sid = defaults.string(forKey: Key.selected).flatMap({ UUID(uuidString: $0) }),
           loadedPlans.contains(where: { $0.id == sid }) {
            selectedPlanID = sid
        } else { selectedPlanID = loadedPlans[0].id }
        if let raw = defaults.object(forKey: Key.ratio) as? Double,
           let decoded = BrewTimerRatio(rawValue: raw) {
            ratio = decoded
        } else { ratio = .sixteen }
    }

    var selectedPlan: BrewTimerPlan { plans.first(where: { $0.id == selectedPlanID }) ?? plans[0] }
    var totalDuration: Int { selectedPlan.duration }
    var remainingTotal: Int { max(0, Int(ceil(Double(totalDuration) - elapsed))) }
    var progress: Double { guard totalDuration > 0 else { return 0 }; return min(1, max(0, elapsed / Double(totalDuration))) }
    var currentStage: BrewTimerStage? {
        guard !selectedPlan.stages.isEmpty else { return nil }
        return selectedPlan.stages[currentStageIndex]
    }
    var nextStage: BrewTimerStage? {
        let index = currentStageIndex + 1
        return index < selectedPlan.stages.count ? selectedPlan.stages[index] : nil
    }
    var stageRemaining: Int { guard let next = nextStage else { return remainingTotal }; return max(0, next.time - Int(elapsed)) }
    var stageProgress: Double {
        guard let current = currentStage, let next = nextStage else { return progress }
        let span = next.time - current.time
        guard span > 0 else { return 1 }
        return min(1, max(0, Double(elapsed) - Double(current.time)) / Double(span))
    }
    var monthRecords: [BrewTimerRecord] {
        let calendar = Calendar.current
        return records.filter { calendar.isDate($0.date, equalTo: Date(), toGranularity: .month) }
    }
    var monthRecordCount: Int { monthRecords.count }
    var monthAverageRating: Double {
        guard !monthRecords.isEmpty else { return 0 }
        return Double(monthRecords.reduce(0) { $0 + $1.rating }) / Double(monthRecords.count)
    }

    func start() {
        guard status != .running else { return }
        if elapsed >= Double(totalDuration) { elapsed = 0; currentStageIndex = 0 }
        status = .running
        timerTask?.cancel()
        // Task 在 @MainActor 上下文创建，继承主 actor 隔离；暂停/重置时取消
        timerTask = Task { [weak self] in
            while let strongSelf = self, strongSelf.status == .running {
                try? await Task.sleep(nanoseconds: 100_000_000)
                strongSelf.tickOnce()
            }
        }
    }

    func pause() {
        guard status == .running else { return }
        status = .paused
        stopTimerTask()
    }

    func resetTimer() { stopTimerTask(); status = .idle; elapsed = 0; currentStageIndex = 0 }

    func skipStage() {
        guard let next = nextStage else { return }
        elapsed = Double(next.time)
        currentStageIndex = min(currentStageIndex + 1, max(0, selectedPlan.stages.count - 1))
        BrewTimerSound.shared.play()
    }

    private func tickOnce() {
        guard status == .running else { return }
        elapsed += 0.1
        let stages = selectedPlan.stages
        var index = 0
        for i in stages.indices where stages[i].time <= Int(elapsed) { index = i }
        if index != currentStageIndex { currentStageIndex = index; BrewTimerSound.shared.play() }
        if elapsed >= Double(totalDuration) {
            elapsed = Double(totalDuration); status = .finished
            BrewTimerSound.shared.play(); stopTimerTask()
        }
    }

    private func stopTimerTask() { timerTask?.cancel(); timerTask = nil }

    func selectPlan(_ id: UUID) {
        guard plans.contains(where: { $0.id == id }) else { return }
        selectedPlanID = id; resetTimer(); save()
    }

    func createCustomPlan() {
        let plan = BrewTimerPlan(name: "自定义方案", coffee: 15, water: 240, temperature: 92, duration: 150,
                                 stages: [BrewTimerStage(time: 0, water: 30, note: "闷蒸 30g")], isCustom: true)
        plans.append(plan); selectedPlanID = plan.id; resetTimer(); save()
    }

    func updatePlan(_ plan: BrewTimerPlan) {
        guard let index = plans.firstIndex(where: { $0.id == plan.id }) else { return }
        plans[index] = plan
        currentStageIndex = min(currentStageIndex, max(0, plan.stages.count - 1))
        save()
    }

    func deletePlan(_ id: UUID) {
        guard let plan = plans.first(where: { $0.id == id }), plan.isCustom, plans.count > 1 else { return }
        plans.removeAll { $0.id == id }
        if selectedPlanID == id { selectedPlanID = plans[0].id }
        resetTimer(); save()
    }

    func addRecord(coffee: Double, water: Int, actualDuration: Int, rating: Int, note: String) {
        let record = BrewTimerRecord(planName: selectedPlan.name, coffee: coffee, water: water,
                                     actualDuration: actualDuration, rating: min(5, max(1, rating)), note: note)
        records.insert(record, at: 0)
        save()
    }

    func deleteRecord(_ id: UUID) { records.removeAll { $0.id == id }; save() }
    func setRatio(_ value: BrewTimerRatio) { ratio = value; save() }
    func applyRatioToPlan() {
        var plan = selectedPlan
        plan.water = Int((plan.coffee * ratio.rawValue).rounded())
        updatePlan(plan)
    }

    private func save() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(plans) { defaults.set(data, forKey: Key.plans) }
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: Key.records) }
        defaults.set(selectedPlanID.uuidString, forKey: Key.selected)
        defaults.set(ratio.rawValue, forKey: Key.ratio)
    }

    private static func stage(_ time: Int, _ water: Int, _ note: String) -> BrewTimerStage {
        BrewTimerStage(time: time, water: water, note: note)
    }

    private static var factoryPlans: [BrewTimerPlan] {
        [
            BrewTimerPlan(name: "V60", coffee: 15, water: 250, temperature: 92, duration: 150,
                          stages: [stage(0, 30, "闷蒸 30g"), stage(45, 150, "注至 150g"), stage(90, 250, "注至 250g")]),
            BrewTimerPlan(name: "蛋糕杯", coffee: 20, water: 300, temperature: 91, duration: 180,
                          stages: [stage(0, 40, "闷蒸 40g"), stage(45, 180, "注至 180g"), stage(100, 300, "注至 300g")]),
            BrewTimerPlan(name: "爱乐压", coffee: 14, water: 220, temperature: 85, duration: 120,
                          stages: [stage(0, 220, "注满 220g"), stage(30, 220, "轻柔搅拌"), stage(60, 220, "盖上滤盖"), stage(90, 220, "缓慢压榨")]),
            BrewTimerPlan(name: "法压", coffee: 30, water: 500, temperature: 93, duration: 240,
                          stages: [stage(0, 500, "注满 500g"), stage(60, 500, "静置浸泡"), stage(180, 500, "下压滤杯")])
        ]
    }
}
