import Foundation
import AVFoundation
import SwiftUI

// MARK: - 模块前缀 SR（SpeechReader），避免与工程内已有类型重名

/// 朗读队列中的单句。
struct SRSentence: Identifiable, Equatable {
    var id: Int
    var text: String

    init(id: Int, text: String) {
        self.id = id
        self.text = text
    }
}

/// 播放状态。
enum SRPlaybackState: String, Equatable {
    case idle = "空闲"
    case playing = "朗读中"
    case paused = "已暂停"
}

/// 朗读历史记录（本地持久化到 UserDefaults）。
struct SRHistoryItem: Codable, Identifiable, Equatable {
    var id: UUID
    var text: String
    var voiceIdentifier: String
    var voiceName: String
    var rate: Double
    var pitch: Double
    var createdAt: Date
    var completed: Bool

    // 必填参数在前，带默认值的参数放最后，严格按声明顺序传参
    init(
        text: String,
        voiceIdentifier: String,
        voiceName: String,
        rate: Double,
        pitch: Double,
        completed: Bool,
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) {
        self.text = text
        self.voiceIdentifier = voiceIdentifier
        self.voiceName = voiceName
        self.rate = rate
        self.pitch = pitch
        self.completed = completed
        self.id = id
        self.createdAt = createdAt
    }
}

// MARK: - 语音合成回调代理

/// AVSpeechSynthesizer 的回调代理；系统回调可能不在主线程，统一切回主线程后再通知 Core 刷新 UI。
final class SRSynthesizerDelegate: NSObject, AVSpeechSynthesizerDelegate {
    weak var owner: SRReaderCore?

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async {
                work()
            }
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        onMain { [weak self] in
            self?.owner?.handleDidStart(utterance)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onMain { [weak self] in
            self?.owner?.handleDidFinish(utterance)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onMain { [weak self] in
            self?.owner?.handleDidCancel(utterance)
        }
    }

    func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString characterRange: NSRange,
        utterance: AVSpeechUtterance
    ) {
        onMain { [weak self] in
            self?.owner?.handleWillSpeak(characterRange, utterance: utterance)
        }
    }
}

// MARK: - 核心状态管理

/// 长文本朗读器核心：分段队列、语音/语速/音调、播放控制、逐句进度、朗读历史。
final class SRReaderCore: ObservableObject {
    // 输入与朗读参数
    @Published var inputText: String = ""
    @Published var rate: Float = AVSpeechUtteranceDefaultSpeechRate
    @Published var pitch: Float = 1.0
    @Published var selectedVoiceIdentifier: String = ""
    @Published var availableVoices: [AVSpeechSynthesisVoice] = []

    // 朗读队列与进度
    @Published var sentences: [SRSentence] = []
    @Published var currentSentenceIndex: Int = 0
    @Published var progress: Double = 0
    @Published var playbackState: SRPlaybackState = .idle

    // 历史与提示
    @Published var history: [SRHistoryItem] = []
    @Published var lastMessage: String?

    private let synthesizer: AVSpeechSynthesizer
    private let callbackDelegate: SRSynthesizerDelegate
    // 每条 utterance 对应的句序号与字符长度，用于进度计算，避免依赖 speechString 的类型差异
    private var utteranceInfo: [ObjectIdentifier: (index: Int, length: Int)] = [:]
    private var intraSentenceProgress: Double = 0
    private var didSpeakThisSession = false

    private static let historyKey = "SRReader.history.v1"
    private static let historyLimit = 50

    init() {
        let synthesizer = AVSpeechSynthesizer()
        let delegate = SRSynthesizerDelegate()
        self.synthesizer = synthesizer
        self.callbackDelegate = delegate
        synthesizer.delegate = delegate
        delegate.owner = self
        loadHistory()
        refreshVoices()
        configureAudioSession()
    }

    // MARK: - 语音

    /// 刷新系统可用语音列表，并尽量选中中文或英文语音。
    func refreshVoices() {
        let voices = AVSpeechSynthesisVoice.speechVoices().sorted { lhs, rhs in
            if lhs.language == rhs.language {
                return lhs.name < rhs.name
            }
            return lhs.language < rhs.language
        }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.availableVoices = voices
            let stillValid = voices.contains { $0.identifier == self.selectedVoiceIdentifier }
            if !stillValid {
                let preferred = voices.first { $0.language == "zh-CN" }
                    ?? voices.first { $0.language.hasPrefix("zh") }
                    ?? voices.first { $0.language == "en-US" }
                    ?? voices.first
                self.selectedVoiceIdentifier = preferred?.identifier ?? ""
            }
        }
    }

    private var selectedVoice: AVSpeechSynthesisVoice? {
        availableVoices.first { $0.identifier == selectedVoiceIdentifier }
    }

    /// 使用播放类别，退出到后台后仍能继续朗读；需要 Info.plist 配置 UIBackgroundModes = audio。
    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try session.setActive(true, options: [])
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.lastMessage = "音频会话配置失败：\(error.localizedDescription)"
            }
        }
    }

    // MARK: - 文本分段

    /// 按中英文句末标点与换行把长文本切成句子队列。
    static func segment(_ text: String) -> [SRSentence] {
        let delimiters: [Character] = ["。", "！", "？", "；", ".", "!", "?", ";", "\n"]
        var result: [SRSentence] = []
        var buffer = ""
        var index = 0
        for character in text {
            buffer.append(character)
            if delimiters.contains(character) {
                let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    result.append(SRSentence(id: index, text: trimmed))
                    index += 1
                }
                buffer = ""
            }
        }
        let tail = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty {
            result.append(SRSentence(id: index, text: tail))
        }
        return result
    }

    /// 空闲状态下根据输入文本重建朗读队列。
    func rebuildQueue() {
        guard playbackState == .idle else { return }
        let newSentences = Self.segment(inputText)
        guard newSentences != sentences else { return }
        sentences = newSentences
        currentSentenceIndex = 0
        intraSentenceProgress = 0
        progress = 0
        utteranceInfo.removeAll()
    }

    /// 载入一段包含多句的中文示例文本。
    func loadExample() {
        inputText = "这是一段用于演示长文本朗读的示例。朗读器会把文本按句号、问号、叹号等标点切成句子，逐句朗读并高亮当前句。你可以调节语速和音调，也可以在下方的语音列表中选择不同语言的声音。读完后，这一页会留下一条朗读历史，方便随时回看。"
        rebuildQueue()
    }

    // MARK: - 播放控制

    /// 播放；暂停状态下调用则继续朗读。
    func play() {
        switch playbackState {
        case .playing:
            return
        case .paused:
            synthesizer.continueSpeaking()
            playbackState = .playing
            return
        case .idle:
            break
        }

        if sentences.isEmpty {
            sentences = Self.segment(inputText)
        }
        guard !sentences.isEmpty else {
            lastMessage = "请先输入或粘贴要朗读的文本"
            return
        }
        if currentSentenceIndex >= sentences.count {
            currentSentenceIndex = 0
        }
        intraSentenceProgress = 0
        didSpeakThisSession = false
        playbackState = .playing
        speakCurrentSentence()
    }

    /// 暂停当前句子。
    func pause() {
        guard playbackState == .playing else { return }
        synthesizer.pauseSpeaking(at: .word)
        playbackState = .paused
    }

    /// 停止朗读并重置进度，同时记入一条未完成的朗读历史。
    func stop() {
        guard playbackState != .idle else { return }
        synthesizer.stopSpeaking(at: .immediate)
        playbackState = .idle
        currentSentenceIndex = 0
        intraSentenceProgress = 0
        progress = 0
        utteranceInfo.removeAll()
        commitHistory(completed: false)
    }

    /// 朗读当前句，读完后由代理回调驱动下一句，形成逐句队列。
    private func speakCurrentSentence() {
        guard currentSentenceIndex < sentences.count else {
            playbackState = .idle
            currentSentenceIndex = 0
            intraSentenceProgress = 0
            progress = 0
            commitHistory(completed: true)
            return
        }
        let text = sentences[currentSentenceIndex].text
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = rate
        utterance.pitchMultiplier = pitch
        utterance.volume = 1.0
        if let voice = selectedVoice {
            utterance.voice = voice
        }
        let key = ObjectIdentifier(utterance)
        utteranceInfo[key] = (currentSentenceIndex, NSString(string: text).length)
        synthesizer.speak(utterance)
    }

    // MARK: - 代理回调处理（均在主线程执行）

    func handleDidStart(_ utterance: AVSpeechUtterance) {
        guard playbackState == .playing else { return }
        didSpeakThisSession = true
        if let info = utteranceInfo[ObjectIdentifier(utterance)] {
            currentSentenceIndex = info.index
        }
        intraSentenceProgress = 0
        updateProgress()
    }

    func handleWillSpeak(_ characterRange: NSRange, utterance: AVSpeechUtterance) {
        guard playbackState == .playing else { return }
        guard let info = utteranceInfo[ObjectIdentifier(utterance)] else { return }
        currentSentenceIndex = info.index
        let total = info.length
        let end = min(characterRange.location + characterRange.length, total)
        intraSentenceProgress = total > 0 ? Double(end) / Double(total) : 0
        updateProgress()
    }

    func handleDidFinish(_ utterance: AVSpeechUtterance) {
        guard playbackState == .playing else { return }
        let key = ObjectIdentifier(utterance)
        guard let info = utteranceInfo[key] else { return }
        guard info.index == currentSentenceIndex else { return }
        utteranceInfo.removeValue(forKey: key)
        currentSentenceIndex += 1
        intraSentenceProgress = 0
        updateProgress()
        speakCurrentSentence()
    }

    func handleDidCancel(_ utterance: AVSpeechUtterance) {
        utteranceInfo.removeValue(forKey: ObjectIdentifier(utterance))
    }

    private func updateProgress() {
        guard !sentences.isEmpty else {
            progress = 0
            return
        }
        let value = (Double(currentSentenceIndex) + intraSentenceProgress) / Double(sentences.count)
        progress = min(max(value, 0), 1)
    }

    // MARK: - 朗读历史（UserDefaults 持久化）

    private func commitHistory(completed: Bool) {
        guard didSpeakThisSession else { return }
        didSpeakThisSession = false
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let item = SRHistoryItem(
            text: trimmed,
            voiceIdentifier: selectedVoiceIdentifier,
            voiceName: selectedVoice?.name ?? "系统默认语音",
            rate: Double(rate),
            pitch: Double(pitch),
            completed: completed,
            id: UUID(),
            createdAt: Date()
        )
        history.insert(item, at: 0)
        if history.count > Self.historyLimit {
            history = Array(history.prefix(Self.historyLimit))
        }
        saveHistory()
    }

    func deleteHistory(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
        saveHistory()
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    private func saveHistory() {
        do {
            let data = try JSONEncoder().encode(history)
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        } catch {
            // 持久化失败时静默忽略，不影响朗读功能
        }
    }

    private func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: Self.historyKey) else { return }
        do {
            history = try JSONDecoder().decode([SRHistoryItem].self, from: data)
        } catch {
            history = []
        }
    }
}
