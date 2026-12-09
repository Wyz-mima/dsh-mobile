import Foundation
import SwiftUI

// MARK: - 情绪定义

/// 对白情绪基调：以字符串原始值持久化，避免枚举新增导致旧数据解码失败。
enum RolePlayEmotion: String, Codable, CaseIterable, Identifiable, Hashable {
    case calm = "平静"
    case cheerful = "喜悦"
    case excited = "兴奋"
    case gentle = "温柔"
    case nervous = "紧张"
    case angry = "愤怒"
    case sad = "悲伤"
    case surprised = "惊讶"
    case mysterious = "神秘"

    var id: String { return rawValue }

    /// 中文显示名。
    var displayName: String { return rawValue }

    /// 情绪对应的表情符号，用于时间线标签。
    var emoji: String {
        switch self {
        case .calm: return "😌"
        case .cheerful: return "😊"
        case .excited: return "🤩"
        case .gentle: return "🥰"
        case .nervous: return "😰"
        case .angry: return "😠"
        case .sad: return "😢"
        case .surprised: return "😲"
        case .mysterious: return "🤫"
        }
    }
}

// MARK: - 数据模型

/// 角色卡：一个可参与剧场演出的自定义角色。
struct RolePlayCharacter: Identifiable, Codable, Equatable {
    var id: UUID
    /// 角色名称。
    var name: String
    /// 头像 emoji。
    var avatarEmoji: String
    /// 人设 system prompt。
    var systemPrompt: String
    /// 语气标签（如"傲娇""沉稳"）。
    var toneTag: String

    init(id: UUID = UUID(),
         name: String = "",
         avatarEmoji: String = "🙂",
         systemPrompt: String = "",
         toneTag: String = "温和") {
        self.id = id
        self.name = name
        self.avatarEmoji = avatarEmoji
        self.systemPrompt = systemPrompt
        self.toneTag = toneTag
    }

    /// 名称是否填写完整。
    var isValid: Bool {
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// 单条对白记录（时间线中的一个节点）。
struct RolePlayLine: Identifiable, Codable, Equatable {
    var id: UUID
    /// 发言角色标识；开场白为全零 UUID。
    var characterID: UUID
    /// 发言角色名称（快照，避免角色被删后时间线丢失姓名）。
    var characterName: String
    /// 发言角色头像（快照）。
    var avatarEmoji: String
    /// 对白正文。
    var text: String
    /// 情绪标签。
    var emotion: RolePlayEmotion
    /// 所属轮次；开场白为 0。
    var round: Int
    var timestamp: Date
    /// 是否为旁白开场白。
    var isOpening: Bool
    /// 是否使用了本地模板降级（无网或接口失败）。
    var usedFallback: Bool

    init(id: UUID = UUID(),
         characterID: UUID = UUID(),
         characterName: String = "",
         avatarEmoji: String = "🙂",
         text: String = "",
         emotion: RolePlayEmotion = .calm,
         round: Int = 1,
         timestamp: Date = Date(),
         isOpening: Bool = false,
         usedFallback: Bool = false) {
        self.id = id
        self.characterID = characterID
        self.characterName = characterName
        self.avatarEmoji = avatarEmoji
        self.text = text
        self.emotion = emotion
        self.round = round
        self.timestamp = timestamp
        self.isOpening = isOpening
        self.usedFallback = usedFallback
    }
}

/// 剧场设置。
struct RolePlaySettings: Codable, Equatable {
    /// 场景主题。
    var sceneTheme: String = "雨夜的老茶馆"
    /// 开场白。
    var openingLine: String = "门被推开，带进一股潮湿的凉意。故事，就从这里开始。"
    /// 轮流发言轮数（每轮所有角色各说一次）。
    var totalRounds: Int = 4
    /// 情绪基调：实际情绪在此基调附近波动。
    var emotionBaseline: RolePlayEmotion = .calm
}

/// 写入 UserDefaults 的完整数据。
struct RolePlayStore: Codable {
    var characters: [RolePlayCharacter] = []
    var settings: RolePlaySettings = RolePlaySettings()
    var lines: [RolePlayLine] = []
}

// MARK: - API 数据模型（仅内部使用）

/// OpenAI 兼容接口的一条消息。
private struct RolePlayChatMessage: Codable {
    var role: String
    var content: String
}

/// 请求体。
private struct RolePlayChatRequest: Codable {
    var model: String
    var messages: [RolePlayChatMessage]
    var temperature: Double
}

/// 响应体：只解析需要的字段，其余字段由 JSONDecoder 忽略。
private struct RolePlayChatResponse: Codable {
    var choices: [RolePlayChatChoice]?
}

private struct RolePlayChatChoice: Codable {
    var message: RolePlayChatMessage?
}

// MARK: - 状态管理

/// 角色扮演剧场核心：角色卡增删改、剧场设置、自动轮流演出、API 降级、Markdown 导出与本地持久化。
/// 使用 @MainActor 隔离，保证 @Published 状态更新始终在主线程，避免 UI 刷新竞态。
@MainActor
final class RolePlayTheaterCore: ObservableObject {
    /// 持久化数据（对外只读，修改统一走方法）。
    @Published private(set) var store: RolePlayStore
    /// 是否正在自动演出。
    @Published var isPerforming = false
    /// 是否已经暂停。
    @Published var isPaused = false
    /// 状态提示文案。
    @Published var statusText = "准备就绪"

    private let storageKey = "RolePlayTheater.Store.v1"
    private let apiEndpoint = "https://api.apisfreellm.com/v1/chat/completions"
    private let apiKey = "free"
    private let apiModel = "free-ai"
    /// 自动演出的循环任务；停止或重置时取消。
    private var performanceTask: Task<Void, Never>?

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(RolePlayStore.self, from: data) {
            self.store = decoded
        } else {
            // 首次启动预置三位示例角色，保证无网也能直接演示。
            self.store = RolePlayTheaterCore.defaultStore()
        }
    }

    /// 首次启动的默认剧场。
    private static func defaultStore() -> RolePlayStore {
        var store = RolePlayStore()
        store.characters = [
            RolePlayCharacter(name: "茶馆老板", avatarEmoji: "🧑‍🍳",
                              systemPrompt: "你是民国小镇一家老茶馆的老板，见多识广、说话慢条斯理，总带着看透世事的从容。",
                              toneTag: "沉稳"),
            RolePlayCharacter(name: "远道旅人", avatarEmoji: "🧳",
                              systemPrompt: "你是一位背着行囊远道而来的旅人，来对地方充满好奇，说话带着疲惫却仍兴致勃勃。",
                              toneTag: "好奇"),
            RolePlayCharacter(name: "说书先生", avatarEmoji: "🎭",
                              systemPrompt: "你是茶馆里说书的老先生，语气抑扬顿挫，喜欢卖关子，把每件小事都讲得像传奇。",
                              toneTag: "夸张")
        ]
        return store
    }

    // MARK: 本地持久化

    /// 将当前数据写入 UserDefaults。
    func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // MARK: 计算属性

    /// 计划演出的正式对白总数（不含开场白）。
    var plannedLineCount: Int {
        return store.settings.totalRounds * store.characters.count
    }

    /// 已经演出的正式对白数（不含开场白）。
    var spokenLineCount: Int {
        return store.lines.filter { !$0.isOpening }.count
    }

    /// 演出进度 0...1。
    var progress: Double {
        let total = plannedLineCount
        guard total > 0 else { return 0 }
        return min(1.0, Double(spokenLineCount) / Double(total))
    }

    // MARK: 角色卡增删改

    /// 新增角色。
    func addCharacter(name: String, avatarEmoji: String, systemPrompt: String, toneTag: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        let character = RolePlayCharacter(name: cleanName,
                                          avatarEmoji: avatarEmoji.isEmpty ? "🙂" : avatarEmoji,
                                          systemPrompt: systemPrompt,
                                          toneTag: toneTag)
        store.characters.append(character)
        save()
    }

    /// 编辑角色。
    func updateCharacter(id: UUID, name: String, avatarEmoji: String, systemPrompt: String, toneTag: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        guard let index = store.characters.firstIndex(where: { $0.id == id }) else { return }
        store.characters[index].name = cleanName
        store.characters[index].avatarEmoji = avatarEmoji.isEmpty ? "🙂" : avatarEmoji
        store.characters[index].systemPrompt = systemPrompt
        store.characters[index].toneTag = toneTag
        save()
    }

    /// 删除角色。
    func deleteCharacter(id: UUID) {
        store.characters.removeAll { $0.id == id }
        save()
    }

    /// 调整角色出场顺序（列表拖动）。
    func moveCharacter(from source: IndexSet, to destination: Int) {
        store.characters.move(fromOffsets: source, toOffset: destination)
        save()
    }

    // MARK: 剧场设置

    func updateSceneTheme(_ value: String) {
        store.settings.sceneTheme = value
        save()
    }

    func updateOpeningLine(_ value: String) {
        store.settings.openingLine = value
        save()
    }

    func updateTotalRounds(_ value: Int) {
        store.settings.totalRounds = max(1, min(20, value))
        save()
    }

    func updateEmotionBaseline(_ value: RolePlayEmotion) {
        store.settings.emotionBaseline = value
        save()
    }

    // MARK: 演出控制

    /// 开始（或从头继续）自动演出。
    func startPerformance() {
        guard !store.characters.isEmpty else {
            statusText = "请先添加至少一位角色"
            return
        }
        // 先取消可能存在的旧任务，避免重复循环。
        performanceTask?.cancel()
        performanceTask = nil

        if store.lines.isEmpty {
            appendOpeningLine()
        }
        isPerforming = true
        isPaused = false
        statusText = "演出进行中"
        performanceTask = Task { [weak self] in
            await self?.runLoop()
        }
    }

    /// 暂停自动演出。
    func pausePerformance() {
        guard isPerforming else { return }
        isPaused = true
        statusText = "已暂停"
    }

    /// 继续自动演出。
    func resumePerformance() {
        guard isPerforming else { return }
        isPaused = false
        statusText = "演出进行中"
    }

    /// 停止自动演出（保留已生成对白）。
    func stopPerformance() {
        performanceTask?.cancel()
        performanceTask = nil
        isPerforming = false
        isPaused = false
        statusText = "已停止"
    }

    /// 单步推进一条对白；若正在自动演出会先暂停，避免并发生成。
    func stepOnce() {
        guard !store.characters.isEmpty else { return }
        if isPerforming { pausePerformance() }
        Task { [weak self] in
            await self?.performNextLine()
        }
    }

    /// 重置：清空全部对白记录。
    func resetPerformance() {
        stopPerformance()
        store.lines.removeAll()
        save()
        statusText = "已清空对白记录"
    }

    /// 自动演出主循环：按节奏逐条生成对白，可被取消与暂停。
    private func runLoop() async {
        while !Task.isCancelled {
            if isPaused {
                // 暂停时短暂休眠，避免忙等。
                try? await Task.sleep(nanoseconds: 120_000_000)
                continue
            }
            let finished = await performNextLine()
            if finished { break }
            // 每条对白之间留出间隔，形成自然的戏剧节奏。
            try? await Task.sleep(nanoseconds: 900_000_000)
        }
        if !Task.isCancelled {
            isPerforming = false
            if spokenLineCount >= plannedLineCount {
                statusText = "演出完成"
            }
        }
    }

    /// 生成下一条对白并追加到时间线。
    /// - Returns: true 表示全部轮次已完成。
    @discardableResult
    func performNextLine() async -> Bool {
        let total = plannedLineCount
        guard total > 0 else { return true }
        let spoken = spokenLineCount
        if spoken >= total {
            isPerforming = false
            statusText = "已完成全部 \(total) 条对白"
            return true
        }

        let characters = store.characters
        let index = spoken % characters.count
        let character = characters[index]
        let round = spoken / characters.count + 1
        let emotion = emotionFor(round: round, characterIndex: index)
        let generated = await generateLine(for: character, round: round, emotion: emotion)

        let line = RolePlayLine(characterID: character.id,
                                characterName: character.name,
                                avatarEmoji: character.avatarEmoji,
                                text: generated.text,
                                emotion: emotion,
                                round: round,
                                timestamp: Date(),
                                isOpening: false,
                                usedFallback: generated.fallback)
        store.lines.append(line)
        save()
        statusText = "第 \(round) 轮 · \(character.name) 发言" + (generated.fallback ? "（本地模板）" : "")
        return false
    }

    /// 插入开场白（旁白）。
    private func appendOpeningLine() {
        let text = store.settings.openingLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let line = RolePlayLine(characterID: UUID(),
                                characterName: "旁白",
                                avatarEmoji: "🎭",
                                text: text,
                                emotion: .calm,
                                round: 0,
                                timestamp: Date(),
                                isOpening: true,
                                usedFallback: false)
        store.lines.append(line)
        save()
    }

    /// 根据基调、轮次与角色序号推算本条对白的情绪。
    private func emotionFor(round: Int, characterIndex: Int) -> RolePlayEmotion {
        let all = RolePlayEmotion.allCases
        let baselineIndex = all.firstIndex(of: store.settings.emotionBaseline) ?? 0
        let offset = (round + characterIndex) % 3
        let index = (baselineIndex + offset) % all.count
        return all[index]
    }

    /// 生成对白：优先匿名 API，失败则使用本地模板降级。
    private func generateLine(for character: RolePlayCharacter,
                              round: Int,
                              emotion: RolePlayEmotion) async -> (text: String, fallback: Bool) {
        let messages = buildMessages(for: character, emotion: emotion)
        if let remote = await requestLine(messages: messages) {
            return (remote, false)
        }
        return (localTemplateLine(for: character, round: round, emotion: emotion), true)
    }

    /// 把人设、场景与历史对话组装成 messages。
    private func buildMessages(for character: RolePlayCharacter,
                               emotion: RolePlayEmotion) -> [RolePlayChatMessage] {
        let scene = store.settings.sceneTheme.isEmpty ? "剧场" : store.settings.sceneTheme
        let persona = character.systemPrompt.isEmpty ? "一位友善的普通人" : character.systemPrompt
        let system = "你是「\(character.name)」。人设：\(persona)\n"
            + "语气风格：\(character.toneTag)\n"
            + "当前场景：\(scene)\n"
            + "当前情绪：\(emotion.displayName)\n"
            + "请始终以第一人称用中文发言，保持角色一致性，只输出一句自然对白，不要旁白与解释。"

        var messages = [RolePlayChatMessage(role: "system", content: system)]
        // 只携带最近 12 条历史，控制 token 并保留上下文。
        let history = store.lines.suffix(12).map { line in
            return "\(line.characterName)（\(line.emotion.displayName)）：\(line.text)"
        }.joined(separator: "\n")
        if !history.isEmpty {
            messages.append(RolePlayChatMessage(role: "user", content: "已发生的对话：\n\(history)"))
        }
        messages.append(RolePlayChatMessage(role: "user",
                                            content: "请以「\(character.name)」的身份，用\(emotion.displayName)的情绪接下一句对白。"))
        return messages
    }

    /// 调用匿名 API。任何失败都返回 nil，由调用方降级。
    private func requestLine(messages: [RolePlayChatMessage]) async -> String? {
        guard let url = URL(string: apiEndpoint) else { return nil }
        let payload = RolePlayChatRequest(model: apiModel,
                                          messages: messages,
                                          temperature: 0.85)
        guard let body = try? JSONEncoder().encode(payload) else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 12
        request.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else { return nil }
            let decoded = try JSONDecoder().decode(RolePlayChatResponse.self, from: data)
            let content = decoded.choices?.first?.message?.content?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let text = content, !text.isEmpty else { return nil }
            return text
        } catch {
            // 无网、超时或解析失败：静默降级为本地模板。
            return nil
        }
    }

    /// 本地模板对白：保证离线也能完整演出。
    private func localTemplateLine(for character: RolePlayCharacter,
                                   round: Int,
                                   emotion: RolePlayEmotion) -> String {
        let scene = store.settings.sceneTheme.isEmpty ? "剧场" : store.settings.sceneTheme
        let templates = [
            "（\(scene)）\(character.name)端起茶盏，缓缓说道：「这事儿，倒让我想起一段旧事。」",
            "「\(emotion.displayName)？」\(character.name)挑了挑眉，「你这句话，可真是说到点子上了。」",
            "（\(scene)）\(character.name)往前踱了两步，压低声音：「仔细听，外头好像有动静。」",
            "\(character.name)轻笑一声：「既然都到这儿了，不如把话摊开来说个明白。」",
            "「罢了罢了，」\(character.name)摆摆手，语气里透着\(emotion.displayName)，「今日就当听我讲个痛快。」",
            "（\(scene)）\(character.name)望向窗外，沉默片刻才开口：「有些答案，得等雨停了才知道。」"
        ]
        let seed = round * 7 + character.toneTag.count + character.name.count
        let index = seed % templates.count
        return templates[index]
    }

    // MARK: 导出

    /// 导出剧本为 Markdown 文本。
    func exportMarkdown() -> String {
        let title = store.settings.sceneTheme.isEmpty ? "角色扮演剧场" : store.settings.sceneTheme
        var parts: [String] = []
        parts.append("# \(title)")
        parts.append("")
        parts.append("> 导出时间：\(formatDate(Date()))")
        parts.append("")

        parts.append("## 剧场设置")
        parts.append("")
        parts.append("- 场景主题：\(store.settings.sceneTheme)")
        parts.append("- 开场白：\(store.settings.openingLine)")
        parts.append("- 轮流发言轮数：\(store.settings.totalRounds)")
        parts.append("- 情绪基调：\(store.settings.emotionBaseline.displayName)")
        parts.append("")

        parts.append("## 角色表")
        parts.append("")
        for character in store.characters {
            parts.append("- \(character.avatarEmoji) **\(character.name)**（语气：\(character.toneTag)）")
            parts.append("  - 人设：\(character.systemPrompt.isEmpty ? "（未填写）" : character.systemPrompt)")
        }
        parts.append("")

        parts.append("## 对白记录")
        parts.append("")
        if store.lines.isEmpty {
            parts.append("_暂无对白记录_")
        } else {
            for line in store.lines {
                let roundTag = line.isOpening ? "开场" : "第 \(line.round) 轮"
                parts.append("### \(line.avatarEmoji) \(line.characterName) · \(line.emotion.emoji) \(line.emotion.displayName)")
                parts.append("")
                parts.append("\(roundTag) · \(formatTime(line.timestamp))\(line.usedFallback ? " · 本地模板" : "")")
                parts.append("")
                parts.append(line.text)
                parts.append("")
            }
        }
        return parts.joined(separator: "\n")
    }

    /// 格式化日期（中文环境）。
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    /// 格式化时分。
    private func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
