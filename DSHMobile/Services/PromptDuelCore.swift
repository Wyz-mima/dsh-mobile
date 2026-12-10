import Foundation

// MARK: - 胜者枚举（避免用 String 承担错误语义）
enum PromptDuelWinner: String, Codable, CaseIterable, Equatable {
    case none   // 未投票
    case a      // 候选 A 胜
    case b      // 候选 B 胜
    case tie    // 平局

    var label: String {
        switch self {
        case .none: return "未投票"
        case .a:    return "A 胜"
        case .b:    return "B 胜"
        case .tie:  return "平局"
        }
    }
}

// MARK: - 单侧评分（相关度 / 清晰度 / 创意，各 1-5）
struct PromptDuelScore: Codable, Equatable {
    var relevance: Int = 3
    var clarity: Int = 3
    var creativity: Int = 3

    var average: Double {
        Double(relevance + clarity + creativity) / 3.0
    }
}

// MARK: - 一场对战记录（持久化到 UserDefaults）
struct PromptDuelRecord: Codable, Identifiable, Equatable {
    var id: UUID
    var task: String
    var promptA: String
    var promptB: String
    var answerA: String
    var answerB: String
    var winner: PromptDuelWinner
    var scoreA: PromptDuelScore
    var scoreB: PromptDuelScore
    var aiUsed: Bool
    var date: Date

    init(
        id: UUID = UUID(),
        task: String,
        promptA: String,
        promptB: String,
        answerA: String,
        answerB: String,
        winner: PromptDuelWinner = .none,
        scoreA: PromptDuelScore = PromptDuelScore(),
        scoreB: PromptDuelScore = PromptDuelScore(),
        aiUsed: Bool = false,
        date: Date = Date()
    ) {
        self.id = id
        self.task = task
        self.promptA = promptA
        self.promptB = promptB
        self.answerA = answerA
        self.answerB = answerB
        self.winner = winner
        self.scoreA = scoreA
        self.scoreB = scoreB
        self.aiUsed = aiUsed
        self.date = date
    }
}

// MARK: - 一次生成结果（含降级说明，不抛错）
struct PromptDuelResult {
    let answerA: String
    let answerB: String
    let aiUsed: Bool
    let note: String
}

// MARK: - 统计
struct PromptDuelStats {
    let total: Int
    let aWins: Int
    let bWins: Int
    let ties: Int
    let averageA: Double
    let averageB: Double

    var overallAverage: Double {
        total == 0 ? 0 : (averageA + averageB) / 2.0
    }
    var aWinRate: Double { total == 0 ? 0 : Double(aWins) / Double(total) }
    var bWinRate: Double { total == 0 ? 0 : Double(bWins) / Double(total) }
}

// MARK: - 示例题目
struct PromptDuelExample: Identifiable {
    let id: String
    let title: String
    let task: String
    let promptA: String
    let promptB: String
}

// MARK: - 核心：生成 + 存储 + 统计
final class PromptDuelCore: ObservableObject {
    @Published private(set) var records: [PromptDuelRecord] = []

    private let storageKey = "promptduel.records.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    // MARK: 公开入口：生成 A / B 两份回答，任何失败都降级为本地模拟
    func generate(task: String, promptA: String, promptB: String, useAI: Bool) async -> PromptDuelResult {
        let localA = localSimulate(prompt: promptA, task: task, label: "A")
        let localB = localSimulate(prompt: promptB, task: task, label: "B")

        guard useAI else {
            return PromptDuelResult(
                answerA: localA, answerB: localB,
                aiUsed: false, note: "本地模拟结果（未启用 AI）"
            )
        }

        if let pair = await aiGenerate(task: task, promptA: promptA, promptB: promptB) {
            return PromptDuelResult(
                answerA: pair.0, answerB: pair.1,
                aiUsed: true, note: "AI 生成完成"
            )
        }

        return PromptDuelResult(
            answerA: localA, answerB: localB,
            aiUsed: false, note: "AI 失败，已用本地模拟结果"
        )
    }

    // MARK: AI 请求（失败返回 nil，由调用方降级）
    private func aiGenerate(task: String, promptA: String, promptB: String) async -> (String, String)? {
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20

        let instruction = "你是一个提示词评测助手。任务是：\(task)。下面给出两条候选提示词 A 和 B，请分别严格遵守各自提示词的意图给出回答。只返回 JSON，格式为 {\"a\":\"A的回答\",\"b\":\"B的回答\"}，不要输出多余文字。"
        let content = instruction + "\n\n【候选提示词 A】\n" + promptA + "\n\n【候选提示词 B】\n" + promptB
        let body: [String: Any] = [
            "model": "free-ai",
            "messages": [["role": "user", "content": content]],
            "stream": false
        ]

        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        request.httpBody = httpBody

        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let text = message["content"] as? String else { return nil }

        let jsonText = extractJSONObject(from: text)
        guard let obj = (try? JSONSerialization.jsonObject(with: Data(jsonText.utf8))) as? [String: Any],
              let a = obj["a"] as? String,
              let b = obj["b"] as? String,
              !a.isEmpty, !b.isEmpty else { return nil }

        return (a, b)
    }

    /// 去掉代码块围栏等非 JSON 字符，只保留最外层 {...}
    private func extractJSONObject(from text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = s.firstIndex(of: "{"), let end = s.lastIndex(of: "}"), start <= end {
            s = String(s[start...end])
        }
        return s
    }

    // MARK: 本地模拟输出：对提示词内容做简单变换展示
    private func localSimulate(prompt: String, task: String, label: String) -> String {
        let cleanPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTask = task.trimmingCharacters(in: .whitespacesAndNewlines)
        let preview = cleanPrompt.isEmpty ? "（该提示词为空）" : String(cleanPrompt.prefix(160))
        let taskText = cleanTask.isEmpty ? "未命名任务" : cleanTask
        return """
        【本地模拟 · 候选 \(label)】
        任务：\(taskText)

        按候选 \(label) 的提示词意图，示例回答如下：

        \(preview)

        —— 本条为本地模拟输出，便于离线对比两条提示词的表达差异。
        """
    }

    // MARK: 持久化
    func addRecord(_ record: PromptDuelRecord) {
        records.insert(record, at: 0)
        save()
    }

    func deleteRecord(_ record: PromptDuelRecord) {
        records.removeAll { $0.id == record.id }
        save()
    }

    func deleteRecords(at offsets: IndexSet) {
        records.remove(atOffsets: offsets)
        save()
    }

    func clearAll() {
        records.removeAll()
        save()
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([PromptDuelRecord].self, from: data) else { return }
        records = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: storageKey)
    }

    // MARK: 统计
    var stats: PromptDuelStats {
        let total = records.count
        let aWins = records.filter { $0.winner == .a }.count
        let bWins = records.filter { $0.winner == .b }.count
        let ties = records.filter { $0.winner == .tie }.count
        let averageA = total == 0 ? 0 : records.reduce(0.0) { $0 + $1.scoreA.average } / Double(total)
        let averageB = total == 0 ? 0 : records.reduce(0.0) { $0 + $1.scoreB.average } / Double(total)
        return PromptDuelStats(
            total: total, aWins: aWins, bWins: bWins, ties: ties,
            averageA: averageA, averageB: averageB
        )
    }

    // MARK: 内置示例题目
    static let examples: [PromptDuelExample] = [
        PromptDuelExample(
            id: "ex1",
            title: "产品功能文案",
            task: "为一款专注类 App 的「勿扰模式」写一句功能介绍",
            promptA: "用一句话介绍专注类 App 的勿扰模式，要求简洁有力，不超过 20 个字。",
            promptB: "请以资深产品经理的口吻，写一句突出“隔绝干扰、进入心流”的勿扰模式介绍，可带一点情绪价值。"
        ),
        PromptDuelExample(
            id: "ex2",
            title: "技术概念解释",
            task: "向非技术同事解释什么是「向量数据库」",
            promptA: "用一句话解释向量数据库是什么。",
            promptB: "用一个生活中的比喻向完全不懂技术的同事解释向量数据库，并说明它和传统数据库的区别，控制在 100 字内。"
        ),
        PromptDuelExample(
            id: "ex3",
            title: "邮件语气改写",
            task: "把催促进度写得既不冒犯又有效",
            promptA: "帮我写一封邮件催促进度。",
            promptB: "写一段温和但明确的中文工作消息，提醒对方项目进度已落后两天，给出具体截止时间，并表达愿意提供支持，语气专业友好。"
        ),
        PromptDuelExample(
            id: "ex4",
            title: "创意短故事",
            task: "以「雨夜的便利店」为开头写一个微小说开头",
            promptA: "以“雨夜的便利店”为开头写一个故事。",
            promptB: "以“雨夜的便利店”为开头，写一个 80 字以内的悬疑微小说开头，要求出现一个反常细节，并留下悬念，不要解释原因。"
        )
    ]
}
