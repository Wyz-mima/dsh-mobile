import Foundation
import SwiftUI
import AVFoundation
import UIKit

// MARK: - 数据模型（全部带 MeditationTimer 前缀，避免全局命名空间冲突）

/// 正念冥想预设时长
struct MeditationTimerPreset: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var minutes: Int
    var symbol: String
    var tintHex: String

    init(id: String, name: String, minutes: Int, symbol: String, tintHex: String) {
        self.id = id
        self.name = name
        self.minutes = minutes
        self.symbol = symbol
        self.tintHex = tintHex
    }
}

/// 背景音波形类型
enum MeditationTimerToneKind: String, Codable, CaseIterable, Identifiable {
    case sine = "正弦音"
    case square = "方波音"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .sine: return "waveform.path"
        case .square: return "waveform.path.ecg"
        }
    }

    /// 生成音色所用的基频
    var frequency: Double {
        switch self {
        case .sine: return 261.63
        case .square: return 196.00
        }
    }
}

/// 呼吸引导阶段
enum MeditationTimerBreathPhase: String, Codable, CaseIterable, Identifiable {
    case inhale = "吸气"
    case hold = "屏息"
    case exhale = "呼气"
    case rest = "停顿"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .inhale: return "arrow.up.circle"
        case .hold: return "pause.circle"
        case .exhale: return "arrow.down.circle"
        case .rest: return "minus.circle"
        }
    }
}

/// 呼吸节奏引导方案（吸 / 屏 / 呼 / 停，单位秒）
struct MeditationTimerBreathPattern: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var desc: String
    var inhale: Int
    var hold: Int
    var exhale: Int
    var rest: Int

    var cycleSeconds: Int { inhale + hold + exhale + rest }

    var summary: String {
        "\(inhale)-\(hold)-\(exhale)-\(rest)"
    }

    init(id: String, name: String, desc: String, inhale: Int, hold: Int, exhale: Int, rest: Int) {
        self.id = id
        self.name = name
        self.desc = desc
        self.inhale = inhale
        self.hold = hold
        self.exhale = exhale
        self.rest = rest
    }
}

/// 会话结束后的心情记录
enum MeditationTimerMood: String, Codable, CaseIterable, Identifiable {
    case calm = "平静"
    case focused = "专注"
    case relaxed = "放松"
    case restless = "浮躁"
    case sleepy = "困倦"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .calm: return "leaf"
        case .focused: return "target"
        case .relaxed: return "cloud"
        case .restless: return "tornado"
        case .sleepy: return "moon"
        }
    }

    var tintHex: String {
        switch self {
        case .calm: return "5E9E8B"
        case .focused: return "6C8EBF"
        case .relaxed: return "7FB3D5"
        case .restless: return "D49B6C"
        case .sleepy: return "9B8EC4"
        }
    }
}

/// 已完成的一次冥想会话
struct MeditationTimerSession: Codable, Identifiable, Hashable {
    var id: UUID
    var presetName: String
    var plannedSeconds: Int
    var actualSeconds: Int
    var completedAt: Date
    var mood: MeditationTimerMood
    var toneKind: MeditationTimerToneKind?
    var breathPatternName: String
    var note: String

    init(
        presetName: String,
        plannedSeconds: Int,
        actualSeconds: Int,
        completedAt: Date = Date(),
        mood: MeditationTimerMood = .calm,
        toneKind: MeditationTimerToneKind? = nil,
        breathPatternName: String = "",
        note: String = "",
        id: UUID = UUID()
    ) {
        self.id = id
        self.presetName = presetName
        self.plannedSeconds = plannedSeconds
        self.actualSeconds = actualSeconds
        self.completedAt = completedAt
        self.mood = mood
        self.toneKind = toneKind
        self.breathPatternName = breathPatternName
        self.note = note
    }
}

/// 偏好设置
struct MeditationTimerSettings: Codable {
    var selectedPresetID: String = "min10"
    var customMinutes: Int = 15
    var toneEnabled: Bool = false
    var toneKind: MeditationTimerToneKind = .sine
    var toneVolume: Float = 0.25
    var breathPatternID: String = "natural"
    var guideEnabled: Bool = true
    var hapticsEnabled: Bool = true
}

// MARK: - 核心逻辑

final class MeditationTimerCore: ObservableObject {

    static let shared = MeditationTimerCore()

    // MARK: 公开状态

    @Published var presets: [MeditationTimerPreset] = MeditationTimerCore.defaultPresets
    @Published var breathPatterns: [MeditationTimerBreathPattern] = MeditationTimerCore.defaultPatterns
    @Published var sessions: [MeditationTimerSession] = []
    @Published var settings: MeditationTimerSettings = MeditationTimerSettings()

    @Published var isRunning = false
    @Published var isPaused = false
    @Published var totalSeconds: Int = 600
    @Published var remainingSeconds: Int = 600
    @Published var elapsedSeconds: Int = 0

    @Published var breathPhase: MeditationTimerBreathPhase = .inhale
    @Published var breathPhaseRemaining: Int = 0
    @Published var breathPhaseProgress: Double = 0

    @Published var lastCompletedSessionID: UUID?
    @Published var showingCompletion = false

    // MARK: 私有状态

    private var timer: Timer?
    private var sessionStartDate: Date?
    private var sessionEndDate: Date?
    private var pausedRemaining: TimeInterval = 0

    private var audioPlayer: AVAudioPlayer?

    private let settingsKey = "dshmobile_meditationtimer_settings_v1"
    private let sessionsKey = "dshmobile_meditationtimer_sessions_v1"

    // MARK: 内置数据

    private static let defaultPresets: [MeditationTimerPreset] = [
        MeditationTimerPreset(id: "min5", name: "短时静心", minutes: 5, symbol: "leaf", tintHex: "5E9E8B"),
        MeditationTimerPreset(id: "min10", name: "日常冥想", minutes: 10, symbol: "sparkles", tintHex: "6C8EBF"),
        MeditationTimerPreset(id: "min20", name: "深度冥想", minutes: 20, symbol: "moon.stars", tintHex: "8E6CBF"),
        MeditationTimerPreset(id: "min30", name: "长时修行", minutes: 30, symbol: "circle.lefthalf.filled", tintHex: "BF8E6C")
    ]

    private static let defaultPatterns: [MeditationTimerBreathPattern] = [
        MeditationTimerBreathPattern(id: "natural", name: "自然呼吸", desc: "吸 4 · 呼 6，最易上手", inhale: 4, hold: 0, exhale: 6, rest: 0),
        MeditationTimerBreathPattern(id: "box", name: "箱式呼吸", desc: "四段各 4 秒，稳定心绪", inhale: 4, hold: 4, exhale: 4, rest: 4),
        MeditationTimerBreathPattern(id: "478", name: "4-7-8 放松", desc: "吸 4 · 屏 7 · 呼 8，助眠放松", inhale: 4, hold: 7, exhale: 8, rest: 0),
        MeditationTimerBreathPattern(id: "gentle", name: "舒缓呼吸", desc: "吸 5 · 呼 5，平稳舒缓", inhale: 5, hold: 0, exhale: 5, rest: 0)
    ]

    // MARK: 生命周期

    private init() {
        load()
        prepareDuration()
        updateBreath(elapsed: 0)
    }

    deinit {
        timer?.invalidate()
        audioPlayer?.stop()
    }

    // MARK: 计算属性

    var plannedSeconds: Int {
        if settings.selectedPresetID == "custom" {
            return max(60, settings.customMinutes * 60)
        }
        return (presets.first(where: { $0.id == settings.selectedPresetID })?.minutes ?? 10) * 60
    }

    var selectedPreset: MeditationTimerPreset? {
        presets.first(where: { $0.id == settings.selectedPresetID })
    }

    var currentPattern: MeditationTimerBreathPattern? {
        breathPatterns.first(where: { $0.id == settings.breathPatternID })
    }

    var progressFraction: Double {
        guard totalSeconds > 0 else { return 0 }
        return min(1, max(0, Double(elapsedSeconds) / Double(totalSeconds)))
    }

    var isIdle: Bool { !isRunning && !isPaused }

    var totalSessions: Int { sessions.count }

    var totalMinutes: Int {
        sessions.reduce(0) { $0 + $1.actualSeconds } / 60
    }

    var todayMinutes: Int {
        let key = makeDateKey(Date())
        return sessions.filter { makeDateKey($0.completedAt) == key }
            .reduce(0) { $0 + $1.actualSeconds } / 60
    }

    var averageMinutes: Int {
        guard !sessions.isEmpty else { return 0 }
        return totalMinutes / sessions.count
    }

    var currentStreak: Int {
        let keys = Set(sessions.map { makeDateKey($0.completedAt) })
        let cal = Calendar.current
        var cursor = cal.startOfDay(for: Date())
        if !keys.contains(makeDateKey(cursor)) {
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = prev
        }
        var streak = 0
        while streak < 3650 {
            let key = makeDateKey(cursor)
            guard keys.contains(key) else { break }
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return streak
    }

    var longestStreak: Int {
        let keys = sessions.map { makeDateKey($0.completedAt) }
        let unique = Array(Set(keys)).sorted()
        guard var prevDate = dateFromKey(unique.first ?? "") else { return 0 }
        var best = 1
        var run = 1
        for key in unique.dropFirst() {
            guard let d = dateFromKey(key) else { continue }
            let gap = Calendar.current.dateComponents([.day], from: prevDate, to: d).day ?? 99
            if gap == 1 {
                run += 1
            } else if gap > 1 {
                run = 1
            }
            best = max(best, run)
            prevDate = d
        }
        return max(1, best)
    }

    func moodCount(for mood: MeditationTimerMood) -> Int {
        sessions.filter { $0.mood == mood }.count
    }

    // MARK: 预设 / 设置

    func selectPreset(id: String) {
        guard isIdle else { return }
        settings.selectedPresetID = id
        saveSettings()
        prepareDuration()
    }

    func setCustomMinutes(_ minutes: Int) {
        guard isIdle else { return }
        settings.customMinutes = max(1, min(180, minutes))
        if settings.selectedPresetID != "custom" {
            settings.selectedPresetID = "custom"
        }
        saveSettings()
        prepareDuration()
    }

    func selectBreathPattern(id: String) {
        settings.breathPatternID = id
        saveSettings()
        updateBreath(elapsed: elapsedSeconds)
    }

    func setToneEnabled(_ enabled: Bool) {
        settings.toneEnabled = enabled
        saveSettings()
        if isRunning && !isPaused {
            if enabled {
                startAudio()
            } else {
                fadeOutAudio()
            }
        }
    }

    func setToneKind(_ kind: MeditationTimerToneKind) {
        settings.toneKind = kind
        saveSettings()
        if isRunning && !isPaused && settings.toneEnabled {
            restartAudio()
        }
    }

    func setToneVolume(_ volume: Float) {
        settings.toneVolume = min(1, max(0, volume))
        saveSettings()
        audioPlayer?.volume = settings.toneVolume
    }

    func setGuideEnabled(_ enabled: Bool) {
        settings.guideEnabled = enabled
        saveSettings()
    }

    func setHapticsEnabled(_ enabled: Bool) {
        settings.hapticsEnabled = enabled
        saveSettings()
    }

    // MARK: 计时控制

    func start() {
        if isPaused {
            resume()
            return
        }
        guard isIdle else { return }
        let secs = plannedSeconds
        totalSeconds = secs
        remainingSeconds = secs
        elapsedSeconds = 0
        let now = Date()
        sessionStartDate = now
        sessionEndDate = now.addingTimeInterval(TimeInterval(secs))
        pausedRemaining = 0
        isRunning = true
        isPaused = false
        updateBreath(elapsed: 0)
        if settings.toneEnabled { startAudio() }
        startTimer()
    }

    func pause() {
        guard isRunning && !isPaused, let end = sessionEndDate else { return }
        pausedRemaining = max(0, end.timeIntervalSince(Date()))
        isPaused = true
        stopTimer()
        fadeOutAudio()
    }

    func resume() {
        guard isPaused else { return }
        let now = Date()
        sessionEndDate = now.addingTimeInterval(pausedRemaining)
        sessionStartDate = now.addingTimeInterval(-TimeInterval(totalSeconds) + pausedRemaining)
        pausedRemaining = 0
        isPaused = false
        if settings.toneEnabled { startAudio() }
        startTimer()
    }

    /// 放弃本次会话，不记录统计
    func reset() {
        stopTimer()
        stopAudio()
        isRunning = false
        isPaused = false
        sessionStartDate = nil
        sessionEndDate = nil
        pausedRemaining = 0
        prepareDuration()
        updateBreath(elapsed: 0)
    }

    /// 主动完成并记录本次会话
    func finishSession() {
        guard isRunning || isPaused else { return }
        let actual = min(totalSeconds, max(0, totalSeconds - remainingSeconds))
        let fallback = max(60, actual)
        commitSession(actualSeconds: fallback)
    }

    private func commitSession(actualSeconds: Int) {
        stopTimer()
        stopAudio()
        isRunning = false
        isPaused = false
        sessionStartDate = nil
        sessionEndDate = nil
        pausedRemaining = 0

        let session = MeditationTimerSession(
            presetName: settings.selectedPresetID == "custom"
                ? "自定义 \(settings.customMinutes) 分钟"
                : (selectedPreset?.name ?? "冥想"),
            plannedSeconds: totalSeconds,
            actualSeconds: max(1, actualSeconds),
            completedAt: Date(),
            mood: .calm,
            toneKind: settings.toneEnabled ? settings.toneKind : nil,
            breathPatternName: currentPattern?.name ?? "",
            note: ""
        )
        sessions.insert(session, at: 0)
        if sessions.count > 500 {
            sessions = Array(sessions.prefix(500))
        }
        saveSessions()
        lastCompletedSessionID = session.id
        showingCompletion = true
        lightHaptic()
        prepareDuration()
    }

    private func tick() {
        guard let end = sessionEndDate else { return }
        let remaining = max(0, end.timeIntervalSince(Date()))
        let rounded = Int(ceil(remaining))
        if rounded != remainingSeconds { remainingSeconds = rounded }
        let elapsed = max(0, totalSeconds - rounded)
        if elapsed != elapsedSeconds {
            elapsedSeconds = elapsed
            let oldPhase = breathPhase
            updateBreath(elapsed: elapsed)
            if breathPhase != oldPhase { lightHaptic() }
        }
        if remaining <= 0 {
            commitSession(actualSeconds: totalSeconds)
        }
    }

    private func startTimer() {
        stopTimer()
        let t = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func prepareDuration() {
        let secs = plannedSeconds
        totalSeconds = secs
        remainingSeconds = secs
        elapsedSeconds = 0
    }

    // MARK: 呼吸引导

    private func updateBreath(elapsed: Int) {
        let pattern = currentPattern ?? MeditationTimerCore.defaultPatterns[0]
        let stages: [(MeditationTimerBreathPhase, Int)] = [
            (.inhale, pattern.inhale),
            (.hold, pattern.hold),
            (.exhale, pattern.exhale),
            (.rest, pattern.rest)
        ]
        let cycle = max(1, pattern.cycleSeconds)
        var pos = elapsed % cycle
        for (phase, duration) in stages where duration > 0 {
            if pos < duration {
                breathPhase = phase
                breathPhaseRemaining = duration - pos
                breathPhaseProgress = Double(pos) / Double(duration)
                return
            }
            pos -= duration
        }
        breathPhase = .inhale
        breathPhaseRemaining = 1
        breathPhaseProgress = 0
    }

    // MARK: 心情记录

    func updateLastSession(mood: MeditationTimerMood, note: String) {
        guard let id = lastCompletedSessionID else { return }
        updateSession(id: id, mood: mood, note: note)
    }

    func updateSession(id: UUID, mood: MeditationTimerMood, note: String) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].mood = mood
        sessions[index].note = note
        saveSessions()
    }

    func deleteSession(id: UUID) {
        sessions.removeAll { $0.id == id }
        saveSessions()
    }

    func clearAllSessions() {
        sessions.removeAll()
        saveSessions()
    }

    // MARK: 本地背景音（内存生成 WAV + AVAudioPlayer，淡入淡出）

    private func startAudio() {
        let data = MeditationTimerCore.makeToneData(
            frequency: settings.toneKind.frequency,
            waveform: settings.toneKind,
            sampleRate: 22050,
            duration: 2.0
        )
        do {
            let player = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
            player.numberOfLoops = -1
            player.volume = 0
            player.prepareToPlay()
            player.play()
            player.setVolume(settings.toneVolume, fadeDuration: 1.5)
            audioPlayer = player
        } catch {
            audioPlayer = nil
        }
    }

    private func restartAudio() {
        stopAudio()
        startAudio()
    }

    private func fadeOutAudio() {
        guard let player = audioPlayer else { return }
        audioPlayer = nil
        player.setVolume(0, fadeDuration: 0.8)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            player.stop()
        }
    }

    private func stopAudio() {
        audioPlayer?.stop()
        audioPlayer = nil
    }

    private static func makeToneData(
        frequency: Double,
        waveform: MeditationTimerToneKind,
        sampleRate: Int,
        duration: Double
    ) -> Data {
        let sampleCount = max(1, Int(Double(sampleRate) * duration))
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        appendLE32(36 + sampleCount * 2, to: &data)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        appendLE32(16, to: &data)
        appendLE16(1, to: &data)
        appendLE16(1, to: &data)
        appendLE32(sampleRate, to: &data)
        appendLE32(sampleRate * 2, to: &data)
        appendLE16(2, to: &data)
        appendLE16(16, to: &data)
        data.append(contentsOf: Array("data".utf8))
        appendLE32(sampleCount * 2, to: &data)

        for i in 0..<sampleCount {
            let t = Double(i) / Double(sampleRate)
            let phase = t * frequency * 2.0 * Double.pi
            let value: Double
            switch waveform {
            case .square:
                value = sin(phase) >= 0 ? 0.30 : -0.30
            case .sine:
                value = sin(phase) * 0.30
            }
            let clamped = max(-1, min(1, value))
            appendLE16(Int(clamped * 32767), to: &data)
        }
        return data
    }

    private static func appendLE16(_ value: Int, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private static func appendLE32(_ value: Int, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    // MARK: 轻触反馈

    private func lightHaptic() {
        guard settings.hapticsEnabled else { return }
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    // MARK: 日期工具

    private func makeDateKey(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    private func dateFromKey(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        return Calendar.current.date(from: comps)
    }

    // MARK: 持久化

    private func load() {
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(MeditationTimerSettings.self, from: data) {
            settings = decoded
        }
        if let data = UserDefaults.standard.data(forKey: sessionsKey),
           let decoded = try? JSONDecoder().decode([MeditationTimerSession].self, from: data) {
            sessions = decoded
        }
    }

    private func saveSettings() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: settingsKey)
    }

    private func saveSessions() {
        guard let data = try? JSONEncoder().encode(sessions) else { return }
        UserDefaults.standard.set(data, forKey: sessionsKey)
    }
}
