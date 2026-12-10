import Foundation
import AVFoundation
import Speech

// MARK: - 语音速记本核心
//
// 模块前缀统一为 VoiceNotes，避免与工程内已有的「语音转写 / 实时双语字幕 /
// 长文朗读器」等能力重名。本模块定位是「随手语音速记 + 编辑整理 + 标签检索」：
// 用 SFSpeechRecognizer(zh-CN) + AVAudioEngine 边说边转文字，停止后分段入库，
// 支持手动修正、标签、搜索、收藏与 Markdown 导出。
//
// 所有权限失败 / 识别失败路径都会降级为「手动输入速记」，绝不崩溃。
// 类本身不标 @MainActor（便于视图以 @StateObject ... = VoiceNotesCore.shared 引用），
// 系统回调统一通过 DispatchQueue.main.async 回到主线程更新 @Published。

// MARK: - 速记来源

enum VoiceNotesSource: String, Codable, CaseIterable, Identifiable, Hashable {
    case voice
    case manual

    var id: String { rawValue }

    /// 中文展示名
    var label: String {
        switch self {
        case .voice: return "语音"
        case .manual: return "手动"
        }
    }

    /// 系统图标
    var symbol: String {
        switch self {
        case .voice: return "mic.fill"
        case .manual: return "pencil"
        }
    }
}

// MARK: - 排序方式

enum VoiceNotesSortMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case newest
    case oldest
    case title
    case favorite

    var id: String { rawValue }

    /// 中文展示名
    var label: String {
        switch self {
        case .newest: return "最新优先"
        case .oldest: return "最早优先"
        case .title: return "标题排序"
        case .favorite: return "收藏优先"
        }
    }
}

// MARK: - 识别分段

/// 一次速记中的单段文字（时间戳为相对本条速记开始的秒数）
struct VoiceNotesSegment: Codable, Identifiable, Hashable {
    var id: UUID
    var text: String
    var timestamp: TimeInterval

    init(id: UUID = UUID(), text: String, timestamp: TimeInterval) {
        self.id = id
        self.text = text
        self.timestamp = timestamp
    }
}

// MARK: - 速记模型

/// 一条速记：既保存可自由编辑的完整正文，也保留识别分段用于按时间查看
struct VoiceNotesNote: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var body: String
    var segments: [VoiceNotesSegment]
    var tags: [String]
    var isFavorite: Bool
    var sourceRaw: String
    var createdAt: Date
    var updatedAt: Date

    /// 显式构造，参数顺序与存储属性顺序一致；id 为 var 便于复制后赋新 id
    init(id: UUID = UUID(),
         title: String = "",
         body: String = "",
         segments: [VoiceNotesSegment] = [],
         tags: [String] = [],
         isFavorite: Bool = false,
         source: VoiceNotesSource = .voice,
         createdAt: Date = Date(),
         updatedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.body = body
        self.segments = segments
        self.tags = tags
        self.isFavorite = isFavorite
        self.sourceRaw = source.rawValue
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// 来源（读取旧数据容错回退到语音）
    var source: VoiceNotesSource {
        VoiceNotesSource(rawValue: sourceRaw) ?? .voice
    }

    /// 列表用标题：标题为空时取正文首行
    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let firstLine = body
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        if let line = firstLine { return String(line.prefix(18)) }
        return "未命名速记"
    }

    /// 列表用摘要
    var preview: String {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "（空速记）" }
        return String(trimmed.prefix(60))
    }

    /// 正文字数
    var characterCount: Int { body.count }

    /// 分段数（无分段时按正文是否为 1 段计）
    var segmentCount: Int { segments.isEmpty ? (body.isEmpty ? 0 : 1) : segments.count }

    /// 标签行文案
    var tagLine: String {
        tags.isEmpty ? "无标签" : tags.map { "#\($0)" }.joined(separator: " ")
    }

    /// 短时间
    var shortDate: String { VoiceNotesTime.shortDate(createdAt) }

    /// 导出为 Markdown 单条
    var markdown: String {
        var lines: [String] = []
        lines.append("# \(displayTitle)")
        lines.append("")
        lines.append("- 来源：\(source.label)")
        lines.append("- 创建：\(VoiceNotesTime.full(createdAt))")
        lines.append("- 标签：\(tagLine)")
        lines.append("- 字数：\(characterCount) · 分段：\(segmentCount)")
        lines.append("")
        lines.append("## 正文")
        lines.append("")
        if segments.isEmpty {
            lines.append(body)
        } else {
            for segment in segments {
                lines.append("### [\(VoiceNotesTime.text(segment.timestamp))]")
                lines.append("")
                lines.append(segment.text)
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - 时间格式化（带模块前缀）

enum VoiceNotesTime {
    /// mm:ss
    static func text(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// MM-dd HH:mm
    static func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    /// yyyy-MM-dd HH:mm:ss
    static func full(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }
}

// MARK: - 核心状态管理

final class VoiceNotesCore: ObservableObject {
    /// 全局单例
    static let shared = VoiceNotesCore()

    // MARK: @Published 状态

    /// 全部速记
    @Published var notes: [VoiceNotesNote] = []
    /// 搜索关键词
    @Published var searchText: String = ""
    /// 当前标签筛选（空串表示全部）
    @Published var activeTag: String = ""
    /// 仅看收藏
    @Published var showFavoritesOnly: Bool = false
    /// 排序方式
    @Published var sortMode: VoiceNotesSortMode = .newest
    /// 当前选中速记
    @Published var selectedNoteID: UUID?

    /// 是否正在录音识别
    @Published var isRecording: Bool = false
    /// 实时上屏的识别文本
    @Published var liveText: String = ""
    /// 本次录音时长
    @Published var elapsed: TimeInterval = 0
    /// 语音识别授权状态
    @Published var speechStatus: SFSpeechRecognizerAuthorizationStatus = .notDetermined
    /// 麦克风是否授权
    @Published var micGranted: Bool = false
    /// 错误提示
    @Published var errorMessage: String = ""
    /// 状态提示
    @Published var statusMessage: String = "点击麦克风，随手记下想法"
    /// 是否已降级为手动输入
    @Published var isManualMode: Bool = false
    /// 最近一次导出的 Markdown
    @Published var exportedMarkdown: String = ""

    /// 手动新建草稿
    @Published var manualTitle: String = ""
    @Published var manualBody: String = ""
    @Published var manualTags: String = ""

    /// 编辑中的速记
    @Published var editingNoteID: UUID?
    @Published var editTitle: String = ""
    @Published var editBody: String = ""
    @Published var editTags: String = ""

    // MARK: 持久化键

    private let kNotes = "VN_notes_v1"
    private let kSortMode = "VN_sortMode_v1"
    private let kFavoritesOnly = "VN_favoritesOnly_v1"
    private let kActiveTag = "VN_activeTag_v1"

    // MARK: 识别引擎私有状态

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var hasTap = false
    private var recordingStart: Date?
    private var recordingCommitted = false
    private var tickTimer: Timer?
    private var fallbackWork: DispatchWorkItem?

    // 单例私有构造
    private init() {
        loadFromDisk()
        refreshAuthorizationStatus()
    }

    // MARK: - 权限

    /// 同步读取当前授权状态
    func refreshAuthorizationStatus() {
        speechStatus = SFSpeechRecognizer.authorizationStatus()
        micGranted = AVAudioSession.sharedInstance().recordPermission == .granted
    }

    /// 异步申请语音识别 + 麦克风权限（系统回调不在主线程，统一切回主线程）
    func requestPermissions() {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async { self?.speechStatus = status }
        }
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async { self?.micGranted = granted }
        }
    }

    /// 识别前置条件是否就绪
    private var recognizerReady: Bool {
        guard speechStatus == .authorized, micGranted else { return false }
        return recognizer?.isAvailable ?? false
    }

    // MARK: - 语音识别

    /// 开始一次语音速记；任一前置条件不满足都优雅降级为手动输入
    func startRecording() {
        guard !isRecording else { return }
        errorMessage = ""
        statusMessage = "正在准备语音识别…"

        guard recognizerReady, let recognizer = recognizer else {
            degradeToManual(reason: "语音识别或麦克风尚未授权 / 当前不可用")
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            degradeToManual(reason: "音频会话启动失败：\(error.localizedDescription)")
            return
        }

        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        recordingCommitted = false
        recordingStart = Date()
        elapsed = 0
        liveText = ""
        isManualMode = false

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
        }
        hasTap = true

        do {
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            teardownAudio()
            degradeToManual(reason: "麦克风启动失败：\(error.localizedDescription)")
            return
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async { [weak self] in
                self?.handleRecognition(result: result, error: error)
            }
        }

        isRecording = true
        startTicker()
        scheduleFallbackCommit()
        statusMessage = "正在聆听，说完后点圆钮完成"
    }

    /// 用户点「完成」：结束音频流，等待最终回调；超时由兜底任务收尾
    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        stopTicker()
        recognitionRequest?.endAudio()
        if hasTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
        if audioEngine.isRunning { audioEngine.stop() }
        statusMessage = "正在整理识别结果…"
    }

    /// 放弃本次录音（离开页面时调用）
    func abortRecording() {
        guard isRecording else { return }
        isRecording = false
        recordingCommitted = true
        fallbackWork?.cancel()
        fallbackWork = nil
        teardownAudio()
        liveText = ""
        statusMessage = "已取消本次速记"
    }

    /// 处理 Speech 回调（已切换至主线程）
    private func handleRecognition(result: SFSpeechRecognitionResult?, error: Error?) {
        guard !recordingCommitted else { return }
        if let result = result {
            let text = result.bestTranscription.formattedString
            liveText = text
            if result.isFinal {
                commitRecording(text: text)
                return
            }
        }
        if error != nil && isRecording {
            // 识别意外中断：保留已识别部分，绝不丢数据
            commitRecording(text: liveText)
        }
    }

    /// 兜底：部分机型停止后不回 final，延时用当前文本收尾
    private func scheduleFallbackCommit() {
        fallbackWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.commitRecording(text: self.liveText)
        }
        fallbackWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    /// 将本次识别结果落库
    private func commitRecording(text raw: String) {
        guard !recordingCommitted else { return }
        recordingCommitted = true
        fallbackWork?.cancel()
        fallbackWork = nil
        let duration = recordingStart.map { Date().timeIntervalSince($0) } ?? 0
        teardownAudio()

        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            liveText = ""
            degradeToManual(reason: "没有识别到语音内容")
            return
        }

        let note = VoiceNotesNote(
            title: "语音速记 · \(VoiceNotesTime.shortDate(Date()))",
            body: text,
            segments: segmentsFromText(text, duration: duration),
            tags: [],
            source: .voice
        )
        notes.insert(note, at: 0)
        selectedNoteID = note.id
        liveText = ""
        elapsed = 0
        isManualMode = false
        statusMessage = "已生成速记：\(note.segmentCount) 段 · \(text.count) 字"
        saveToDisk()
    }

    /// 从整段文字重建分段（编辑正文后也用它刷新，保证导出与正文一致）
    private func segmentsFromText(_ text: String, duration: TimeInterval) -> [VoiceNotesSegment] {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let count = max(1, lines.count)
        let step = duration / Double(count)
        var result: [VoiceNotesSegment] = []
        for line in lines {
            let pieces = line.components(separatedBy: CharacterSet(charactersIn: "。！？!?；;"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            for piece in pieces {
                result.append(VoiceNotesSegment(
                    text: piece,
                    timestamp: Double(result.count) * max(0.5, step)
                ))
            }
        }
        if result.isEmpty {
            result.append(VoiceNotesSegment(text: text, timestamp: 0))
        }
        return result
    }

    /// 降级为手动输入（不弹崩溃、不丢草稿）
    private func degradeToManual(reason: String) {
        isManualMode = true
        isRecording = false
        liveText = ""
        errorMessage = ""
        teardownAudio()
        statusMessage = "\(reason)，已切换为手动输入速记"
    }

    /// 彻底清理音频与识别资源
    private func teardownAudio() {
        if hasTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
        if audioEngine.isRunning { audioEngine.stop() }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isRecording = false
        stopTicker()
        recordingStart = nil
    }

    // MARK: - 计时

    private func startTicker() {
        stopTicker()
        let timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self = self, let start = self.recordingStart else { return }
            self.elapsed = Date().timeIntervalSince(start)
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func stopTicker() {
        tickTimer?.invalidate()
        tickTimer = nil
    }

    // MARK: - 手动速记

    /// 用手动草稿新建速记（也是识别失败时的主要入口）
    func addManualNote() {
        let title = manualTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = manualBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty || !body.isEmpty else {
            statusMessage = "请输入标题或内容后再保存"
            return
        }
        let note = VoiceNotesNote(
            title: title.isEmpty ? "手动速记 · \(VoiceNotesTime.shortDate(Date()))" : title,
            body: body,
            tags: parseTags(manualTags),
            source: .manual
        )
        notes.insert(note, at: 0)
        selectedNoteID = note.id
        manualTitle = ""
        manualBody = ""
        manualTags = ""
        isManualMode = false
        statusMessage = "已保存手动速记"
        saveToDisk()
    }

    /// 解析标签字符串（支持中英文逗号、空格、# 号）
    func parseTags(_ raw: String) -> [String] {
        let cleaned = raw.replacingOccurrences(of: "，", with: ",")
        let parts = cleaned.components(separatedBy: CharacterSet(charactersIn: ",# \n"))
        var result: [String] = []
        for part in parts {
            let tag = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if !tag.isEmpty, !result.contains(tag), result.count < 8 {
                result.append(String(tag.prefix(12)))
            }
        }
        return result
    }

    // MARK: - 编辑整理

    /// 进入编辑（手动修正识别文本）
    func beginEditing(noteID: UUID) {
        guard let note = notes.first(where: { $0.id == noteID }) else { return }
        editingNoteID = note.id
        editTitle = note.title
        editBody = note.body
        editTags = note.tags.joined(separator: ", ")
    }

    /// 保存编辑
    func commitEditing() {
        guard let id = editingNoteID,
              let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let title = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = editBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty || !body.isEmpty else {
            statusMessage = "内容不能为空"
            return
        }
        notes[index].title = title
        notes[index].body = body
        notes[index].tags = parseTags(editTags)
        notes[index].segments = segmentsFromText(body, duration: 0)
        notes[index].updatedAt = Date()
        editingNoteID = nil
        statusMessage = "速记已更新"
        saveToDisk()
    }

    /// 放弃编辑
    func cancelEditing() {
        editingNoteID = nil
        editTitle = ""
        editBody = ""
        editTags = ""
    }

    // MARK: - 增删改与标签

    /// 收藏 / 取消收藏
    func toggleFavorite(id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isFavorite.toggle()
        notes[index].updatedAt = Date()
        statusMessage = notes[index].isFavorite ? "已加入收藏" : "已取消收藏"
        saveToDisk()
    }

    /// 删除速记
    func deleteNote(id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let removed = notes.remove(at: index)
        if selectedNoteID == id { selectedNoteID = nil }
        if editingNoteID == id { cancelEditing() }
        statusMessage = "已删除「\(removed.displayTitle)」"
        saveToDisk()
    }

    /// 复制速记（id 为 var，可赋新值）
    func duplicateNote(id: UUID) {
        guard let source = notes.first(where: { $0.id == id }) else { return }
        var copy = source
        copy.id = UUID()
        copy.title = source.displayTitle + " 副本"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        copy.isFavorite = false
        notes.insert(copy, at: 0)
        selectedNoteID = copy.id
        statusMessage = "已复制速记"
        saveToDisk()
    }

    /// 为速记追加标签
    func addTag(id: UUID, rawTag: String) {
        let tags = parseTags(rawTag)
        guard !tags.isEmpty else { return }
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        for tag in tags where !notes[index].tags.contains(tag) {
            notes[index].tags.append(tag)
        }
        notes[index].updatedAt = Date()
        statusMessage = "标签已更新"
        saveToDisk()
    }

    /// 移除速记的某个标签
    func removeTag(id: UUID, tag: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].tags.removeAll { $0 == tag }
        if activeTag == tag { activeTag = "" }
        notes[index].updatedAt = Date()
        saveToDisk()
    }

    // MARK: - 筛选设置

    func setActiveTag(_ tag: String) {
        activeTag = (tag == "全部") ? "" : tag
        saveToDisk()
    }

    func setSortMode(_ mode: VoiceNotesSortMode) {
        sortMode = mode
        saveToDisk()
    }

    func setShowFavoritesOnly(_ value: Bool) {
        showFavoritesOnly = value
        saveToDisk()
    }

    // MARK: - 派生数据

    /// 编辑面板当前指向的速记
    var selectedNote: VoiceNotesNote? {
        guard let id = editingNoteID ?? selectedNoteID else { return nil }
        return notes.first { $0.id == id }
    }

    /// 全部标签（去重排序）
    var allTags: [String] {
        var set = Set<String>()
        for note in notes {
            for tag in note.tags { set.insert(tag) }
        }
        return set.sorted()
    }

    /// 按搜索 / 标签 / 收藏筛选并排序后的速记
    var filteredNotes: [VoiceNotesNote] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var result = notes.filter { note in
            if showFavoritesOnly && !note.isFavorite { return false }
            if !activeTag.isEmpty && !note.tags.contains(activeTag) { return false }
            if query.isEmpty { return true }
            let haystack = (note.title + " " + note.body + " " + note.tags.joined(separator: " "))
                .lowercased()
            return haystack.contains(query)
        }
        switch sortMode {
        case .newest:
            result.sort { $0.createdAt > $1.createdAt }
        case .oldest:
            result.sort { $0.createdAt < $1.createdAt }
        case .title:
            result.sort { $0.displayTitle < $1.displayTitle }
        case .favorite:
            result.sort {
                if $0.isFavorite != $1.isFavorite { return $0.isFavorite }
                return $0.createdAt > $1.createdAt
            }
        }
        return result
    }

    var totalNotes: Int { notes.count }
    var favoriteCount: Int { notes.filter { $0.isFavorite }.count }
    var voiceCount: Int { notes.filter { $0.source == .voice }.count }
    var manualCount: Int { notes.filter { $0.source == .manual }.count }
    var totalCharacters: Int { notes.reduce(0) { $0 + $1.characterCount } }
    var totalSegments: Int { notes.reduce(0) { $0 + $1.segmentCount } }
    var tagCount: Int { allTags.count }

    // MARK: - 导出 Markdown

    /// 导出当前筛选结果（为空时导出全部）
    func generateExport() {
        let targets = filteredNotes.isEmpty ? notes : filteredNotes
        let header = "# 语音速记本导出\n\n共 \(targets.count) 条 · 生成于 \(VoiceNotesTime.full(Date()))\n\n---\n\n"
        let body = targets.map { $0.markdown }.joined(separator: "\n\n---\n\n")
        exportedMarkdown = header + body
        statusMessage = "已生成 Markdown（\(targets.count) 条）"
    }

    /// 导出单条
    func generateExport(for id: UUID) {
        guard let note = notes.first(where: { $0.id == id }) else { return }
        exportedMarkdown = note.markdown
        statusMessage = "已导出「\(note.displayTitle)」"
    }

    // MARK: - 本地持久化

    private func loadFromDisk() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: kNotes),
           let list = try? JSONDecoder().decode([VoiceNotesNote].self, from: data) {
            notes = list
        }
        if let raw = defaults.string(forKey: kSortMode),
           let mode = VoiceNotesSortMode(rawValue: raw) {
            sortMode = mode
        }
        showFavoritesOnly = defaults.bool(forKey: kFavoritesOnly)
        activeTag = defaults.string(forKey: kActiveTag) ?? ""
    }

    private func saveToDisk() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(notes) {
            defaults.set(data, forKey: kNotes)
        }
        defaults.set(sortMode.rawValue, forKey: kSortMode)
        defaults.set(showFavoritesOnly, forKey: kFavoritesOnly)
        defaults.set(activeTag, forKey: kActiveTag)
    }
}
