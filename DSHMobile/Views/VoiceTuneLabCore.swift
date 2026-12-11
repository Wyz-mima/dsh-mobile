//
//  VoiceTuneLabCore.swift
//  DSHMobile · round11 batch2 · 多模态 / 语音
//  语音朗读参数实验室：系统 TTS 调音 + 朗读队列 + 高亮跟踪 + 本地持久化。
//  AVFoundation 全程 #if canImport 保护；无引擎走 Timer 演示模式，界面不崩溃、零权限。
//

import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif

// MARK: - 数据结构（带模块前缀）

struct VoiceTuneLabVoice: Identifiable, Codable, Hashable {
    let identifier: String
    let displayName: String
    let language: String
    var id: String { identifier }
    init(identifier: String, displayName: String, language: String) {
        self.identifier = identifier; self.displayName = displayName; self.language = language
    }
}

struct VoiceTuneLabPreset: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var rateMultiplier: Float
    var pitchMultiplier: Float
    var volume: Float
    var pauseScale: Float
    var voiceIdentifier: String
    init(id: UUID, name: String, rateMultiplier: Float, pitchMultiplier: Float,
         volume: Float, pauseScale: Float, voiceIdentifier: String) {
        self.id = id; self.name = name
        self.rateMultiplier = rateMultiplier; self.pitchMultiplier = pitchMultiplier
        self.volume = volume; self.pauseScale = pauseScale; self.voiceIdentifier = voiceIdentifier
    }
}

struct VoiceTuneLabHighlightParts { var before: String; var current: String; var after: String }
private struct VoiceTuneLabSegment { let text: String; let baseOffset: Int; let delay: TimeInterval }

#if canImport(AVFoundation)
private final class VoiceTuneLabSpeechDelegate: NSObject, AVSpeechSynthesizerDelegate {
    weak var owner: VoiceTuneLabCore?
    func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance u: AVSpeechUtterance) {
        owner?.handleWillSpeak(r, utterance: u)
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { owner?.handleDidFinishOne() }
}
#endif

// MARK: - 核心逻辑

final class VoiceTuneLabCore: ObservableObject {
    @Published var rateMultiplier: Float = 1.0
    @Published var pitchMultiplier: Float = 1.0
    @Published var volume: Float = 1.0
    @Published var pauseScale: Float = 1.0
    @Published var selectedVoiceIdentifier: String = ""
    @Published var text: String = VoiceTuneLabCore.defaultText
    @Published var availableVoices: [VoiceTuneLabVoice] = []
    @Published var presets: [VoiceTuneLabPreset] = []
    @Published var highlightLocation: Int = -1
    @Published var highlightLength: Int = 0
    @Published var isSpeaking: Bool = false
    @Published var isPaused: Bool = false
    @Published var isDemoMode: Bool = false
    @Published var segmentCount: Int = 0
    @Published var statusMessage: String = "就绪"
    private let defaults = UserDefaults.standard
    private let configKey = "VoiceTuneLab.current.v1"
    private let presetsKey = "VoiceTuneLab.presets.v1"
    private let textKey = "VoiceTuneLab.text.v1"
    private var demoTimer: Timer?
    private var demoStep: Int = 2
    #if canImport(AVFoundation)
    private var synthesizer: AVSpeechSynthesizer?
    private var speechDelegate: VoiceTuneLabSpeechDelegate?
    private var utteranceOffsets: [ObjectIdentifier: Int] = [:]
    private var finishedCount: Int = 0
    #endif
    static let defaultText = "你好，欢迎使用语音调音台。这是一段用于试听的示例文本，你可以调节语速、音调、音量和停顿，然后重新朗读。Hello, welcome to Voice Tune Lab!"
    static let fallbackVoices: [VoiceTuneLabVoice] = [
        VoiceTuneLabVoice(identifier: "demo-zh", displayName: "演示声音 · 普通话", language: "zh-CN"),
        VoiceTuneLabVoice(identifier: "demo-en", displayName: "演示声音 · English", language: "en-US")
    ]
    init() {
        let voices = VoiceTuneLabCore.systemVoices()
        let resolved = voices.isEmpty ? VoiceTuneLabCore.fallbackVoices : voices
        availableVoices = resolved
        isDemoMode = voices.isEmpty
        if selectedVoiceIdentifier.isEmpty { selectedVoiceIdentifier = resolved.first?.identifier ?? "" }
        loadCurrentSettings()
        loadPresets()
        if text.isEmpty { text = VoiceTuneLabCore.defaultText }
        statusMessage = isDemoMode ? "演示模式（未检测到语音引擎）" : "系统语音引擎就绪"
    }
    deinit {
        demoTimer?.invalidate()
        #if canImport(AVFoundation)
        synthesizer?.stopSpeaking(at: .immediate)
        #endif
    }
    private static func systemVoices() -> [VoiceTuneLabVoice] {
        #if canImport(AVFoundation)
        return AVSpeechSynthesisVoice.speechVoices().map {
            VoiceTuneLabVoice(identifier: $0.identifier, displayName: $0.name, language: $0.language)
        }
        #else
        return []
        #endif
    }
    func refreshVoices() {
        let voices = VoiceTuneLabCore.systemVoices()
        if !voices.isEmpty { availableVoices = voices; isDemoMode = false; statusMessage = "系统语音引擎就绪" }
    }
    func speak() {
        stop()
        let content = text
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            statusMessage = "请先输入要朗读的文本"; return
        }
        let segments = VoiceTuneLabCore.buildSegments(from: content, pauseScale: pauseScale)
        segmentCount = segments.count
        if isDemoMode { startDemo(from: 0); return }
        #if canImport(AVFoundation)
        ensureSynthesizer()
        utteranceOffsets.removeAll()
        finishedCount = 0
        for seg in segments {
            let utterance = AVSpeechUtterance(string: seg.text)
            utterance.rate = VoiceTuneLabCore.clampedRate(rateMultiplier)
            utterance.pitchMultiplier = pitchMultiplier
            utterance.volume = volume
            utterance.postUtteranceDelay = seg.delay
            if !selectedVoiceIdentifier.isEmpty, let voice = AVSpeechSynthesisVoice(identifier: selectedVoiceIdentifier) {
                utterance.voice = voice
            }
            utteranceOffsets[ObjectIdentifier(utterance)] = seg.baseOffset
            synthesizer?.speak(utterance)
        }
        isSpeaking = true; isPaused = false
        statusMessage = "朗读中 · \(segments.count) 段"
        #else
        startDemo(from: 0)
        #endif
    }
    func stop() {
        #if canImport(AVFoundation)
        synthesizer?.stopSpeaking(at: .immediate); utteranceOffsets.removeAll()
        #endif
        stopTimer()
        isSpeaking = false; isPaused = false; highlightLocation = -1; highlightLength = 0
        statusMessage = "已停止"
    }
    func togglePauseResume() {
        guard isSpeaking else { return }
        if isPaused {
            if isDemoMode { startDemo(from: highlightLocation) }
            else {
                #if canImport(AVFoundation)
                synthesizer?.continueSpeaking()
                #endif
            }
            isPaused = false; statusMessage = "继续朗读"
        } else {
            if isDemoMode { stopTimer() }
            else {
                #if canImport(AVFoundation)
                synthesizer?.pauseSpeaking(at: .immediate)
                #endif
            }
            isPaused = true; statusMessage = "已暂停"
        }
    }
    private static func buildSegments(from fullText: String, pauseScale: Float) -> [VoiceTuneLabSegment] {
        var result: [VoiceTuneLabSegment] = []
        var current = ""; var offset = 0
        let strongBreak: Set<Character> = ["。", "！", "？", ".", "!", "?", "\n"]
        let weakBreak: Set<Character> = ["，", "；", "、", "：", ",", ";", ":"]
        for ch in fullText {
            current.append(ch)
            if strongBreak.contains(ch) || weakBreak.contains(ch) {
                let scale: Double = strongBreak.contains(ch) ? 1.0 : 0.5
                result.append(VoiceTuneLabSegment(text: current, baseOffset: offset, delay: Double(pauseScale) * scale * 0.45))
                offset += current.utf16.count; current = ""
            }
        }
        if !current.isEmpty {
            result.append(VoiceTuneLabSegment(text: current, baseOffset: offset, delay: Double(pauseScale) * 0.45))
        }
        return result
    }
    #if canImport(AVFoundation)
    private func ensureSynthesizer() {
        if synthesizer == nil {
            let synth = AVSpeechSynthesizer()
            let delegate = VoiceTuneLabSpeechDelegate()
            delegate.owner = self; synth.delegate = delegate
            synthesizer = synth; speechDelegate = delegate
        }
    }
    private static func clampedRate(_ multiplier: Float) -> Float {
        let raw = AVSpeechUtteranceDefaultSpeechRate * multiplier
        return min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, raw))
    }
    fileprivate func handleWillSpeak(_ range: NSRange, utterance: AVSpeechUtterance) {
        highlightLocation = (utteranceOffsets[ObjectIdentifier(utterance)] ?? 0) + range.location
        highlightLength = range.length
    }
    fileprivate func handleDidFinishOne() {
        finishedCount += 1
        if finishedCount >= segmentCount { finishSpeech() }
    }
    #endif
    private func startDemo(from startLocation: Int) {
        stopTimer()
        isSpeaking = true; isPaused = false
        let total = text.utf16.count
        var location = max(0, startLocation)
        highlightLocation = location; highlightLength = min(3, max(0, total - location))
        demoStep = max(1, Int(round(Double(rateMultiplier) * 2.0)))
        let timer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: true) { [weak self] timer in
            guard let strongSelf = self else { timer.invalidate(); return }
            let next = location + strongSelf.demoStep
            if next >= total { timer.invalidate(); strongSelf.finishSpeech() }
            else { location = next; strongSelf.highlightLocation = location; strongSelf.highlightLength = min(3, total - location) }
        }
        demoTimer = timer
        statusMessage = "演示朗读中（本地模拟）"
    }
    private func stopTimer() { demoTimer?.invalidate(); demoTimer = nil }
    private func finishSpeech() {
        stopTimer()
        isSpeaking = false; isPaused = false; highlightLocation = -1; highlightLength = 0
        statusMessage = "朗读完成"
    }
    var highlightParts: VoiceTuneLabHighlightParts {
        let full = text; let loc = highlightLocation
        guard loc >= 0, loc < full.utf16.count else {
            return VoiceTuneLabHighlightParts(before: full, current: "", after: "")
        }
        let end16 = min(loc + max(1, highlightLength), full.utf16.count)
        let startIndex = String.Index(utf16Offset: loc, in: full)
        let endIndex = String.Index(utf16Offset: end16, in: full)
        return VoiceTuneLabHighlightParts(before: String(full[..<startIndex]),
                                          current: String(full[startIndex..<endIndex]),
                                          after: String(full[endIndex...]))
    }
    private func currentPreset(named name: String) -> VoiceTuneLabPreset {
        VoiceTuneLabPreset(id: UUID(), name: name, rateMultiplier: rateMultiplier,
                           pitchMultiplier: pitchMultiplier, volume: volume,
                           pauseScale: pauseScale, voiceIdentifier: selectedVoiceIdentifier)
    }
    func saveCurrentSettings() {
        if let data = try? JSONEncoder().encode(currentPreset(named: "当前配置")) { defaults.set(data, forKey: configKey) }
        defaults.set(text, forKey: textKey)
        statusMessage = "配置已保存到本机"
    }
    func loadCurrentSettings() {
        if let data = defaults.data(forKey: configKey),
           let preset = try? JSONDecoder().decode(VoiceTuneLabPreset.self, from: data) { applyValues(from: preset) }
        if let savedText = defaults.string(forKey: textKey), !savedText.isEmpty { text = savedText }
    }
    private func applyValues(from preset: VoiceTuneLabPreset) {
        let (r, p, v, s) = (preset.rateMultiplier, preset.pitchMultiplier, preset.volume, preset.pauseScale)
        rateMultiplier = r; pitchMultiplier = p; volume = v; pauseScale = s
        if !preset.voiceIdentifier.isEmpty { selectedVoiceIdentifier = preset.voiceIdentifier }
    }
    func savePreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let preset = currentPreset(named: trimmed.isEmpty ? "未命名方案" : trimmed)
        var list = presets
        list.append(preset); presets = list
        persistPresets()
        statusMessage = "已保存方案：\(preset.name)"
    }
    func applyPreset(_ preset: VoiceTuneLabPreset) {
        applyValues(from: preset)
        statusMessage = "已应用方案：\(preset.name)"
    }
    func deletePresets(at offsets: IndexSet) {
        var list = presets
        list.remove(atOffsets: offsets); presets = list
        persistPresets(); statusMessage = "方案已删除"
    }
    func resetToDefaults() {
        rateMultiplier = 1.0; pitchMultiplier = 1.0; volume = 1.0; pauseScale = 1.0
        statusMessage = "已恢复默认参数"
    }
    private func persistPresets() {
        if let data = try? JSONEncoder().encode(presets) { defaults.set(data, forKey: presetsKey) }
    }
    private func loadPresets() {
        if let data = defaults.data(forKey: presetsKey),
           let list = try? JSONDecoder().decode([VoiceTuneLabPreset].self, from: data) { presets = list }
    }
}
