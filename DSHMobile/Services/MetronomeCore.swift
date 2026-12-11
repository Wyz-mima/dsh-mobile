import Foundation
import AVFoundation
import UIKit
// MARK: - 速度术语预设
struct MetronomeTempoPreset: Identifiable, Codable, Hashable {
    let name: String
    let meaning: String
    let bpm: Int
    var id: String { name }
    /// 内置意大利速度术语（取常用区间代表值）
    static let builtIns: [MetronomeTempoPreset] = [
        MetronomeTempoPreset(name: "Grave", meaning: "极慢、庄严", bpm: 32),
        MetronomeTempoPreset(name: "Largo", meaning: "宽广、缓慢", bpm: 50),
        MetronomeTempoPreset(name: "Adagio", meaning: "柔板", bpm: 68),
        MetronomeTempoPreset(name: "Andante", meaning: "行板", bpm: 90),
        MetronomeTempoPreset(name: "Moderato", meaning: "中板", bpm: 112),
        MetronomeTempoPreset(name: "Allegro", meaning: "快板", bpm: 132),
        MetronomeTempoPreset(name: "Vivace", meaning: "活泼快板", bpm: 158),
        MetronomeTempoPreset(name: "Presto", meaning: "急板", bpm: 184),
        MetronomeTempoPreset(name: "Prestissimo", meaning: "最急板", bpm: 216)
    ]
}

// MARK: - 拍号（决定每小节拍数与重音位置）
enum MetronomeTimeSignature: String, CaseIterable, Identifiable, Codable {
    case twoFour = "2/4", threeFour = "3/4", fourFour = "4/4", sixEight = "6/8"
    var id: String { rawValue }

    var beatsPerBar: Int {
        switch self {
        case .twoFour: return 2
        case .threeFour: return 3
        case .fourFour: return 4
        case .sixEight: return 6
        }
    }
    /// 重音拍索引（0 基）；6/8 为复拍子，落在第 1、4 拍
    var accentBeats: [Int] {
        switch self {
        case .sixEight: return [0, 3]
        default: return [0]
        }
    }
}

// MARK: - 每拍细分
enum MetronomeSubdivision: Int, CaseIterable, Identifiable, Codable {
    case quarter = 1, eighth = 2, sixteenth = 4
    var id: Int { rawValue }

    var label: String {
        switch self {
        case .quarter: return "1/4 四分"
        case .eighth: return "1/8 八分"
        case .sixteenth: return "1/16 十六分"
        }
    }
}

// MARK: - 渐快练习 / 持久化设置
struct MetronomeAccelerando: Codable {
    var isEnabled = false
    var startBPM = 80
    var targetBPM = 160
    var stepBPM = 4
    var barsPerStep = 2
}

struct MetronomeSettings: Codable {
    var bpm = 100
    var timeSignature: MetronomeTimeSignature = .fourFour
    var subdivision: MetronomeSubdivision = .quarter
    var accelerando = MetronomeAccelerando()
}

// MARK: - 本地存储（UserDefaults + JSON）
final class MetronomeStore {
    private let defaults: UserDefaults
    private let settingsKey = "deepseek.metronome.settings.v1"
    private let presetsKey = "deepseek.metronome.presets.v1"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func loadSettings() -> MetronomeSettings {
        guard let data = defaults.data(forKey: settingsKey),
              let value = try? JSONDecoder().decode(MetronomeSettings.self, from: data) else {
            return MetronomeSettings()
        }
        return value
    }
    func saveSettings(_ settings: MetronomeSettings) {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: settingsKey) }
    }
    func loadCustomPresets() -> [MetronomeTempoPreset] {
        guard let data = defaults.data(forKey: presetsKey),
              let list = try? JSONDecoder().decode([MetronomeTempoPreset].self, from: data) else { return [] }
        return list
    }
    func saveCustomPresets(_ list: [MetronomeTempoPreset]) {
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: presetsKey) }
    }
}

// MARK: - 合成 click（AVAudioEngine，无音频文件依赖）
final class MetronomeAudioEngine {
    enum ClickKind: Hashable { case accent, beat, subdivision }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffers: [ClickKind: AVAudioPCMBuffer] = [:]

    init() {
        let rate: Double = 44100
        if let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            buffers[.accent] = Self.makeClick(frequency: 1320, amplitude: 0.90, rate: rate)
            buffers[.beat] = Self.makeClick(frequency: 880, amplitude: 0.55, rate: rate)
            buffers[.subdivision] = Self.makeClick(frequency: 620, amplitude: 0.26, rate: rate)
        }
    }
    /// 首次播放激活音频会话，忽略静音键
    func activate() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        if !engine.isRunning { try? engine.start() }
    }
    func play(_ kind: ClickKind) {
        if !engine.isRunning { try? engine.start() }
        guard let buffer = buffers[kind] else { return }
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !player.isPlaying { player.play() }
    }
    /// 指数衰减短促正弦 click；不同频率区分重音/弱拍/细分
    private static func makeClick(frequency: Double, amplitude: Float, rate: Double) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(rate * 0.06)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return nil }
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            channel[i] = Float(sin(2.0 * Double.pi * frequency * t) * exp(-t * 55.0)) * amplitude
        }
        return buffer
    }
}

// MARK: - 后台定时器（DispatchSourceTimer，毫秒周期，主线程不卡顿）
final class MetronomeTicker {
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.deepseek.metronome.ticker", qos: .userInteractive)

    func start(interval: TimeInterval, handler: @escaping () -> Void) {
        stop()
        let ms = max(10, Int((interval * 1000.0).rounded()))
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now(), repeating: .milliseconds(ms), leeway: .milliseconds(1))
        source.setEventHandler { handler() }
        source.resume()
        timer = source
    }
    func stop() {
        timer?.cancel()
        timer = nil
    }
    deinit { timer?.cancel() }
}

// MARK: - 节拍器主引擎
@MainActor
final class MetronomeEngine: ObservableObject {
    @Published var bpm: Int
    @Published var timeSignature: MetronomeTimeSignature
    @Published var subdivision: MetronomeSubdivision
    @Published var accelerando: MetronomeAccelerando
    @Published var isPlaying = false
    @Published var currentBeat = 0
    @Published var currentSubTick = 0
    @Published var beatCounter = 0
    @Published var barCount = 0
    @Published var tapTempoBPM: Int?
    @Published var tapCount = 0
    @Published var customPresets: [MetronomeTempoPreset] = []

    private let audio: MetronomeAudioEngine
    private let ticker: MetronomeTicker
    private let store: MetronomeStore
    private var tapTimes: [Date] = []
    private var tickIndex = 0

    init() {
        let store = MetronomeStore()
        let settings = store.loadSettings()
        self.store = store
        self.audio = MetronomeAudioEngine()
        self.ticker = MetronomeTicker()
        self.bpm = settings.bpm
        self.timeSignature = settings.timeSignature
        self.subdivision = settings.subdivision
        self.accelerando = settings.accelerando
        self.customPresets = store.loadCustomPresets()
    }
    // MARK: 播放控制
    func togglePlay() {
        if isPlaying { stop() } else { start() }
    }
    func start() {
        audio.activate()
        if accelerando.isEnabled { bpm = accelerando.startBPM }
        barCount = 0
        tickIndex = 0
        currentBeat = 0
        currentSubTick = 0
        beatCounter = 0
        isPlaying = true
        scheduleTicker()
        persistSettings()
    }
    func stop() {
        isPlaying = false
        ticker.stop()
        currentSubTick = 0
    }
    // MARK: BPM / 拍号 / 细分
    func setBPM(_ value: Int) {
        bpm = min(240, max(30, value))
        scheduleTickerIfPlaying()
        persistSettings()
    }
    func stepBPM(_ delta: Int) { setBPM(bpm + delta) }

    func selectTimeSignature(_ value: MetronomeTimeSignature) {
        timeSignature = value
        tickIndex = 0
        currentBeat = 0
        currentSubTick = 0
        persistSettings()
    }
    func selectSubdivision(_ value: MetronomeSubdivision) {
        subdivision = value
        tickIndex = 0
        currentSubTick = 0
        scheduleTickerIfPlaying()
        persistSettings()
    }
    // MARK: Tap Tempo（连续点击取平均间隔）
    func registerTap() {
        let now = Date()
        tapTimes.append(now)
        if tapTimes.count > 8 { tapTimes.removeFirst() }
        tapTimes = tapTimes.filter { now.timeIntervalSince($0) < 2.0 }
        tapCount = tapTimes.count
        guard tapTimes.count >= 2 else { return }
        let intervals = zip(tapTimes, tapTimes.dropFirst()).map { $1.timeIntervalSince($0) }
        let average = intervals.reduce(0, +) / Double(intervals.count)
        guard average > 0 else { return }
        let clamped = min(240, max(30, Int((60.0 / average).rounded())))
        tapTempoBPM = clamped
        setBPM(clamped)
    }
    func resetTapTempo() {
        tapTimes.removeAll()
        tapCount = 0
        tapTempoBPM = nil
    }
    // MARK: 渐快练习
    func updateAccelerando(_ newValue: MetronomeAccelerando) {
        accelerando = newValue
        if newValue.isEnabled {
            bpm = min(240, max(30, newValue.startBPM))
            barCount = 0
            scheduleTickerIfPlaying()
        }
        persistSettings()
    }
    // MARK: 预设速度
    func applyPreset(_ preset: MetronomeTempoPreset) { setBPM(preset.bpm) }

    func addCustomPreset(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = MetronomeTempoPreset(name: trimmed, meaning: "自定义", bpm: bpm)
        if let index = customPresets.firstIndex(where: { $0.name == trimmed }) {
            customPresets[index] = preset
        } else {
            customPresets.append(preset)
        }
        store.saveCustomPresets(customPresets)
    }
    func deleteCustomPreset(_ preset: MetronomeTempoPreset) {
        customPresets.removeAll { $0.id == preset.id }
        store.saveCustomPresets(customPresets)
    }
    // MARK: - 调度内部实现
    private var beatInterval: TimeInterval { 60.0 / Double(bpm) }

    private func scheduleTickerIfPlaying() {
        guard isPlaying else { return }
        scheduleTicker()
    }
    private func scheduleTicker() {
        let interval = beatInterval / Double(subdivision.rawValue)
        ticker.start(interval: interval) { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async { self.handleTick() }
        }
    }
    /// 每个细分单位触发一次：重音 / 弱拍 / 细分音
    private func handleTick() {
        guard isPlaying else { return }
        let unitsPerBar = timeSignature.beatsPerBar * subdivision.rawValue
        let unit = tickIndex % unitsPerBar
        let beat = unit / subdivision.rawValue
        let sub = unit % subdivision.rawValue
        if sub == 0 {
            audio.play(timeSignature.accentBeats.contains(beat) ? .accent : .beat)
            currentBeat = beat
            currentSubTick = 0
            beatCounter += 1
            if beat == 0 { barDidComplete() }
        } else {
            audio.play(.subdivision)
            currentSubTick = sub
        }
        tickIndex += 1
    }
    private func barDidComplete() {
        guard tickIndex > 0 else { return }
        barCount += 1
        guard accelerando.isEnabled, barCount % max(1, accelerando.barsPerStep) == 0 else { return }
        let next = bpm + max(1, accelerando.stepBPM)
        if next <= accelerando.targetBPM {
            bpm = next
            scheduleTicker()
            persistSettings()
        }
    }
    private func persistSettings() {
        store.saveSettings(MetronomeSettings(
            bpm: bpm,
            timeSignature: timeSignature,
            subdivision: subdivision,
            accelerando: accelerando
        ))
    }
}
