import Foundation
import UIKit

// MARK: - 阶段类型（rawValue 即中文提示文字）
enum BreathingPhase: String, Codable, CaseIterable {
    case inhale = "吸气"
    case hold = "屏住"
    case exhale = "呼气"
    case rest = "静息"
}

// MARK: - 单个呼吸阶段
struct BreathingStep: Codable, Hashable {
    var phase: BreathingPhase
    var seconds: Int
}

// MARK: - 呼吸法
struct BreathingMethod: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var icon: String
    var desc: String
    var steps: [BreathingStep]
}

// MARK: - 偏好设置
struct BreathingPreferences: Codable {
    var defaultMethodID: String = "478"
    var cycleTarget: Int = 3
    var hapticsEnabled: Bool = true
    // 每种呼吸法被自定义后的各阶段秒数（key 为 methodID）
    var customDurations: [String: [Int]] = [:]
}

// MARK: - 练习历史记录
struct BreathingRecord: Identifiable, Codable {
    let id: UUID
    let methodName: String
    let cycles: Int
    let duration: TimeInterval
    let date: Date
}

// MARK: - 完成统计（仅界面展示，无需持久化）
struct BreathingSummary {
    var cycles: Int
    var duration: TimeInterval
    var methodName: String
}

// MARK: - 呼吸引导核心
final class BreathingCore: ObservableObject {
    // 呼吸法与选择
    @Published var methods: [BreathingMethod] = []
    @Published var selectedMethodID: String = "478"

    // 会话状态
    @Published var isRunning = false
    @Published var isPaused = false
    @Published var currentStepIndex = 0
    @Published var stepRemaining: TimeInterval = 0
    @Published var completedCycles = 0
    @Published var cycleTarget = 3
    @Published var elapsedTotal: TimeInterval = 0
    @Published var lastSummary: BreathingSummary?

    // 数据与偏好
    @Published var history: [BreathingRecord] = []
    @Published var preferences = BreathingPreferences()

    // 计时锚点（基于绝对时间，避免定时器抖动）
    private var stepEndDate: Date?
    private var sessionStartDate: Date?
    private var accumulatedElapsed: TimeInterval = 0

    private let prefsKey = "dshmobile_breathing_preferences_v1"
    private let historyKey = "dshmobile_breathing_history_v1"

    // 内置呼吸法预设
    private static let presets: [BreathingMethod] = [
        BreathingMethod(id: "478", name: "4-7-8 放松法", icon: "wind",
                        desc: "吸 4 秒 · 屏 7 秒 · 呼 8 秒，助你放松入眠",
                        steps: [BreathingStep(phase: .inhale, seconds: 4),
                                BreathingStep(phase: .hold, seconds: 7),
                                BreathingStep(phase: .exhale, seconds: 8)]),
        BreathingMethod(id: "box", name: "箱式呼吸", icon: "square",
                        desc: "四段各 4 秒，稳定专注、平复情绪",
                        steps: [BreathingStep(phase: .inhale, seconds: 4),
                                BreathingStep(phase: .hold, seconds: 4),
                                BreathingStep(phase: .exhale, seconds: 4),
                                BreathingStep(phase: .rest, seconds: 4)]),
        BreathingMethod(id: "belly", name: "腹式呼吸", icon: "circle",
                        desc: "吸 4 秒 · 呼 6 秒，唤醒腹部深呼吸",
                        steps: [BreathingStep(phase: .inhale, seconds: 4),
                                BreathingStep(phase: .exhale, seconds: 6)])
    ]

    init() {
        load()
    }

    // MARK: - 派生显示
    var currentMethod: BreathingMethod {
        methods.first { $0.id == selectedMethodID } ?? Self.presets[0]
    }

    var currentStep: BreathingStep {
        let steps = currentMethod.steps
        guard !steps.isEmpty else { return BreathingStep(phase: .inhale, seconds: 4) }
        return steps[min(currentStepIndex, steps.count - 1)]
    }

    var currentPhase: BreathingPhase { currentStep.phase }
    var currentStepSeconds: Int { currentStep.seconds }
    var phaseText: String { currentPhase.rawValue }
    var stepRemainingText: String { String(max(0, Int(ceil(stepRemaining)))) }

    func formatDuration(_ value: TimeInterval) -> String {
        let total = max(0, Int(value))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    // MARK: - 定时器刷新（由 View 每 0.1 秒驱动）
    func refresh() {
        guard isRunning, !isPaused, let end = stepEndDate else { return }
        let now = Date()
        if let start = sessionStartDate {
            elapsedTotal = accumulatedElapsed + now.timeIntervalSince(start)
        }
        let remain = end.timeIntervalSince(now)
        if remain > 0 {
            stepRemaining = remain
        } else {
            advanceStep()
        }
    }

    // MARK: - 会话控制
    func toggleSession() {
        if !isRunning {
            beginSession()
        } else if isPaused {
            resumeSession()
        } else {
            pauseSession()
        }
    }

    private func beginSession() {
        guard !methods.isEmpty else { return }
        lastSummary = nil
        completedCycles = 0
        elapsedTotal = 0
        accumulatedElapsed = 0
        currentStepIndex = 0
        isRunning = true
        isPaused = false
        sessionStartDate = Date()
        startStep()
        notifyPhaseChange()
    }

    func pauseSession() {
        guard isRunning, !isPaused else { return }
        isPaused = true
        if let start = sessionStartDate {
            accumulatedElapsed += Date().timeIntervalSince(start)
            sessionStartDate = nil
        }
        if let end = stepEndDate {
            stepRemaining = max(0, end.timeIntervalSince(Date()))
            stepEndDate = nil
        }
    }

    private func resumeSession() {
        guard isRunning, isPaused else { return }
        isPaused = false
        sessionStartDate = Date()
        stepEndDate = Date().addingTimeInterval(stepRemaining)
    }

    func endSession() {
        guard isRunning else { return }
        if completedCycles > 0 || elapsedTotal > 1 {
            addRecord()
        }
        resetSessionState()
    }

    func dismissSummary() {
        lastSummary = nil
    }

    private func finishSession() {
        addRecord()
        lastSummary = BreathingSummary(
            cycles: completedCycles,
            duration: elapsedTotal,
            methodName: currentMethod.name
        )
        resetSessionState()
    }

    private func resetSessionState() {
        isRunning = false
        isPaused = false
        stepEndDate = nil
        sessionStartDate = nil
        accumulatedElapsed = 0
        currentStepIndex = 0
        stepRemaining = Double(currentStepSeconds)
    }

    private func startStep() {
        let seconds = Double(currentStepSeconds)
        stepRemaining = seconds
        stepEndDate = Date().addingTimeInterval(seconds)
    }

    private func advanceStep() {
        let steps = currentMethod.steps
        if currentStepIndex + 1 < steps.count {
            currentStepIndex += 1
            startStep()
        } else {
            completedCycles += 1
            if completedCycles >= cycleTarget {
                finishSession()
                return
            }
            currentStepIndex = 0
            startStep()
        }
        notifyPhaseChange()
    }

    // MARK: - 阶段切换轻震动（静默失败降级）
    private func notifyPhaseChange() {
        guard preferences.hapticsEnabled else { return }
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    // MARK: - 呼吸法与偏好设置
    func selectMethod(id: String) {
        guard !isRunning else { return }
        selectedMethodID = id
        preferences.defaultMethodID = id
        savePreferences()
        currentStepIndex = 0
        stepRemaining = Double(currentStepSeconds)
    }

    func updateCycleTarget(_ value: Int) {
        let v = max(1, min(20, value))
        cycleTarget = v
        preferences.cycleTarget = v
        savePreferences()
    }

    func setHaptics(_ enabled: Bool) {
        preferences.hapticsEnabled = enabled
        savePreferences()
    }

    func updateStepSeconds(methodID: String, stepIndex: Int, seconds: Int) {
        guard !isRunning,
              let mIndex = methods.firstIndex(where: { $0.id == methodID }),
              stepIndex < methods[mIndex].steps.count else { return }
        let clamped = max(1, min(30, seconds))
        methods[mIndex].steps[stepIndex].seconds = clamped
        var custom = preferences.customDurations[methodID] ?? methods[mIndex].steps.map { $0.seconds }
        if custom.count != methods[mIndex].steps.count {
            custom = methods[mIndex].steps.map { $0.seconds }
        }
        custom[stepIndex] = clamped
        preferences.customDurations[methodID] = custom
        savePreferences()
        if methodID == selectedMethodID {
            stepRemaining = Double(currentStepSeconds)
        }
    }

    func resetMethodDurations(methodID: String) {
        guard !isRunning else { return }
        preferences.customDurations.removeValue(forKey: methodID)
        savePreferences()
        rebuildMethods()
        stepRemaining = Double(currentStepSeconds)
    }

    // MARK: - 历史管理
    private func addRecord() {
        let record = BreathingRecord(
            id: UUID(),
            methodName: currentMethod.name,
            cycles: completedCycles,
            duration: elapsedTotal,
            date: Date()
        )
        history.insert(record, at: 0)
        saveHistory()
    }

    func deleteRecords(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
        saveHistory()
    }

    func clearHistory() {
        history = []
        saveHistory()
    }

    // MARK: - 持久化
    private func rebuildMethods() {
        var result = Self.presets
        for i in result.indices {
            if let custom = preferences.customDurations[result[i].id],
               custom.count == result[i].steps.count {
                for j in result[i].steps.indices {
                    result[i].steps[j].seconds = max(1, min(30, custom[j]))
                }
            }
        }
        methods = result
        if !methods.contains(where: { $0.id == selectedMethodID }) {
            selectedMethodID = methods.first?.id ?? "478"
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: prefsKey),
           let prefs = try? JSONDecoder().decode(BreathingPreferences.self, from: data) {
            preferences = prefs
        }
        cycleTarget = max(1, min(20, preferences.cycleTarget))
        selectedMethodID = preferences.defaultMethodID
        if let data = UserDefaults.standard.data(forKey: historyKey),
           let list = try? JSONDecoder().decode([BreathingRecord].self, from: data) {
            history = list
        }
        rebuildMethods()
        currentStepIndex = 0
        stepRemaining = Double(currentStepSeconds)
    }

    private func savePreferences() {
        if let data = try? JSONEncoder().encode(preferences) {
            UserDefaults.standard.set(data, forKey: prefsKey)
        }
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }
}
