import Foundation
import SwiftUI

// MARK: - 模型（统一 ColorPersona 前缀，避免顶层符号冲突）

enum ColorPersonaDimension: String, Codable, CaseIterable, Identifiable {
    case red = "红", yellow = "黄", blue = "蓝", green = "绿"
    var id: String { rawValue }
    var tint: Color {
        switch self {
        case .red: return .red
        case .yellow: return .yellow
        case .blue: return .blue
        case .green: return .green
        }
    }
}

struct ColorPersonaOption: Identifiable, Codable {
    let id: UUID
    let label: String
    let symbol: String
    let redWeight: Double
    let yellowWeight: Double
    let blueWeight: Double
    let greenWeight: Double
    let rgb: [Double]
    init(id: UUID = UUID(), label: String, symbol: String, red: Double, yellow: Double, blue: Double, green: Double, rgb: [Double]) {
        self.id = id; self.label = label; self.symbol = symbol
        self.redWeight = red; self.yellowWeight = yellow; self.blueWeight = blue; self.greenWeight = green; self.rgb = rgb
    }
    var weights: [Double] { [redWeight, yellowWeight, blueWeight, greenWeight] }
    // 意图用 Color(red:green:blue:) 内联，避免全局 init(hex:) 冲突
    var swatchColor: Color { Color(red: rgb[0], green: rgb[1], blue: rgb[2]) }
}

struct ColorPersonaQuestion: Identifiable, Codable {
    let id: UUID
    let prompt: String
    let detail: String
    let options: [ColorPersonaOption]
    init(id: UUID = UUID(), prompt: String, detail: String, options: [ColorPersonaOption]) {
        self.id = id; self.prompt = prompt; self.detail = detail; self.options = options
    }
}

/// 四维得分画像（0~100）
struct ColorPersonaProfile: Codable {
    var red: Double
    var yellow: Double
    var blue: Double
    var green: Double
    init(red: Double = 0, yellow: Double = 0, blue: Double = 0, green: Double = 0) {
        self.red = red; self.yellow = yellow; self.blue = blue; self.green = green
    }
    var values: [Double] { [red, yellow, blue, green] }
    var dominant: ColorPersonaDimension {
        let v = values
        var best = 0
        for i in 1..<4 where v[i] > v[best] { best = i }
        return ColorPersonaDimension.allCases[best]
    }
    static func title(for d: ColorPersonaDimension) -> String {
        switch d {
        case .red: return "红 · 行动者"
        case .yellow: return "黄 · 探索者"
        case .blue: return "蓝 · 思考者"
        case .green: return "绿 · 协调者"
        }
    }
    /// 本地兜底文案：网络失败时保证 UI 不空白
    static func localSummary(for d: ColorPersonaDimension) -> String {
        switch d {
        case .red: return "你像一团跳动的火焰：行动优先、目标感强，遇到机会习惯先冲出去再调整方向。热情会感染身边人，但记得偶尔停下来听一听不同的声音。"
        case .yellow: return "你像午后的阳光：乐观、好奇、点子多，擅长把枯燥的事变得有趣。你用轻松化解紧张，但需要把灵感落到持续而稳定的行动上。"
        case .blue: return "你像一片深潭：理性、细致、重视秩序，做决定前习惯先把信息整理清楚。可靠是你的标签，也别忘了给直觉与冒险留一点位置。"
        case .green: return "你像一片林地：温和、包容、善于照顾别人的感受，是团队里天然的粘合剂。你追求安稳与和谐，也要练习为自己的需求发声。"
        }
    }
}

/// 历史快照，持久化到 UserDefaults
struct ColorPersonaResult: Identifiable, Codable {
    let id: UUID
    let date: Date
    let profile: ColorPersonaProfile
    let dominantRaw: String
    let summary: String
    var aiText: String
    init(id: UUID = UUID(), date: Date = Date(), profile: ColorPersonaProfile, dominantRaw: String, summary: String, aiText: String = "") {
        self.id = id; self.date = date; self.profile = profile
        self.dominantRaw = dominantRaw; self.summary = summary; self.aiText = aiText
    }
    var dominant: ColorPersonaDimension { ColorPersonaDimension(rawValue: dominantRaw) ?? .blue }
}

// 匿名 AI 响应（OpenAI chat/completions 兼容），私有前缀
private struct ColorPersonaAIEnvelope: Decodable { let choices: [ColorPersonaAIChoice] }
private struct ColorPersonaAIChoice: Decodable { let message: ColorPersonaAIMessage }
private struct ColorPersonaAIMessage: Decodable { let content: String }

// MARK: - Core

@MainActor
final class ColorPersonaLabCore: ObservableObject {
    private let baseURL = "https://api.apisfreellm.com/v1"
    private let apiKey = "free"
    private let modelName = "free-ai"
    private let historyKey = "colorPersonaLab.history.v1"

    // 题库固定不变，用静态工厂赋初值，避免在 init 中修改 @Published
    let questions: [ColorPersonaQuestion] = ColorPersonaLabCore.makeQuestionBank()

    @Published var currentIndex: Int = 0
    @Published var selections: [UUID: UUID] = [:]
    @Published var result: ColorPersonaProfile?
    @Published var history: [ColorPersonaResult] = []
    @Published var aiText: String = ""
    @Published var isLoadingAI: Bool = false
    @Published var statusMessage: String = "选择你最心动的色卡，开始测试"

    var currentQuestion: ColorPersonaQuestion? {
        guard questions.indices.contains(currentIndex) else { return nil }
        return questions[currentIndex]
    }
    var isLastQuestion: Bool { currentIndex >= questions.count - 1 }
    var progress: Double {
        guard questions.count > 0 else { return 0 }
        return Double(currentIndex) / Double(questions.count)
    }
    var answeredCount: Int { selections.count }

    func isSelected(_ option: ColorPersonaOption) -> Bool {
        guard let q = currentQuestion else { return false }
        return selections[q.id] == option.id
    }
    func select(option: ColorPersonaOption) {
        guard let q = currentQuestion else { return }
        var copy = selections
        copy[q.id] = option.id
        selections = copy
    }
    func next() {
        guard currentIndex < questions.count - 1 else { return }
        var idx = currentIndex
        idx += 1
        currentIndex = idx
    }
    func back() {
        var idx = currentIndex
        idx = max(0, idx - 1)
        currentIndex = idx
    }
    func resetTest() {
        var idx = 0; currentIndex = idx
        var empty: [UUID: UUID] = [:]; selections = empty
        let cleared: ColorPersonaProfile? = nil; result = cleared
        var text = ""; aiText = text
        var msg = "已重置，开始新的测试"; statusMessage = msg
    }

    /// 本地四维算法：权重累加后归一化到 0~100，并写入历史
    func finishTest() {
        guard answeredCount > 0 else {
            var msg = "请至少完成一道题"; statusMessage = msg; return
        }
        var totals = [0.0, 0.0, 0.0, 0.0]
        for q in questions {
            guard let oid = selections[q.id],
                  let opt = q.options.first(where: { $0.id == oid }) else { continue }
            let w = opt.weights
            for i in 0..<4 { totals[i] += w[i] }
        }
        let ceiling = Double(questions.count) * 10.0
        func percent(_ v: Double) -> Double {
            guard ceiling > 0 else { return 0 }
            return min(100, max(0, v / ceiling * 100))
        }
        let profile = ColorPersonaProfile(red: percent(totals[0]), yellow: percent(totals[1]),
                                          blue: percent(totals[2]), green: percent(totals[3]))
        result = profile
        let local = ColorPersonaProfile.localSummary(for: profile.dominant)
        aiText = local
        let entry = ColorPersonaResult(profile: profile, dominantRaw: profile.dominant.rawValue,
                                       summary: local, aiText: local)
        var items = history
        items.insert(entry, at: 0)
        if items.count > 12 { items = Array(items.prefix(12)) }
        history = items
        persistHistory()
        var msg = "本地画像已生成，正在请求 AI 深度解读…"; statusMessage = msg
        Task { await requestAI(for: profile, resultID: entry.id) }
    }

    /// View 的 onAppear 调用，从 UserDefaults 恢复历史，避免 init 里改 @Published
    func loadHistoryIfNeeded() {
        guard history.isEmpty, let data = UserDefaults.standard.data(forKey: historyKey) else { return }
        do {
            var items = try JSONDecoder().decode([ColorPersonaResult].self, from: data)
            if items.count > 12 { items = Array(items.prefix(12)) }
            history = items
        } catch {
            var empty: [ColorPersonaResult] = []; history = empty
        }
    }
    func clearHistory() {
        var empty: [ColorPersonaResult] = []; history = empty
        persistHistory()
        var msg = "历史记录已清空"; statusMessage = msg
    }
    /// 查看某条历史快照
    func show(entry: ColorPersonaResult) {
        result = entry.profile
        let text = entry.aiText.isEmpty ? ColorPersonaProfile.localSummary(for: entry.dominant) : entry.aiText
        aiText = text
        var msg = "正在查看 " + entry.date.formatted(date: .abbreviated, time: .shortened) + " 的画像"
        statusMessage = msg
    }
    private func persistHistory() {
        do {
            let data = try JSONEncoder().encode(history)
            UserDefaults.standard.set(data, forKey: historyKey)
        } catch {
            // 写盘失败不影响内存态展示
        }
    }

    /// 匿名 AI 深度解读：超时 / 非 2xx / 解析失败 / 空内容一律降级到本地文案
    private func requestAI(for profile: ColorPersonaProfile, resultID: UUID) async {
        isLoadingAI = true
        defer { isLoadingAI = false }
        guard let url = URL(string: baseURL + "/chat/completions") else {
            applyFallback(for: profile, resultID: resultID); return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("Bearer " + apiKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let prompt = "请用中文按色彩性格学（红黄蓝绿四维）解读下面的得分，约150字并给一条成长建议，只输出正文。红 \(Int(profile.red))，黄 \(Int(profile.yellow))，蓝 \(Int(profile.blue))，绿 \(Int(profile.green))。"
        let body: [String: Any] = [
            "model": modelName,
            "messages": [["role": "user", "content": prompt]],
            "temperature": 0.8
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                applyFallback(for: profile, resultID: resultID); return
            }
            let envelope = try JSONDecoder().decode(ColorPersonaAIEnvelope.self, from: data)
            let content = envelope.choices.first?.message.content
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if content.isEmpty {
                applyFallback(for: profile, resultID: resultID)
            } else {
                applyAI(text: content, resultID: resultID)
            }
        } catch {
            applyFallback(for: profile, resultID: resultID)
        }
    }
    private func applyFallback(for profile: ColorPersonaProfile, resultID: UUID) {
        applyAI(text: ColorPersonaProfile.localSummary(for: profile.dominant), resultID: resultID)
        var msg = "AI 不可用，已使用本地解读"; statusMessage = msg
    }
    private func applyAI(text: String, resultID: UUID) {
        aiText = text
        var items = history
        if let idx = items.firstIndex(where: { $0.id == resultID }) {
            items[idx].aiText = text
            history = items
            persistHistory()
        }
    }

    // MARK: 题库（主权重 10，次权重 4）
    nonisolated private static func makeQuestionBank() -> [ColorPersonaQuestion] {
        let R = [0.93, 0.27, 0.29], Y = [0.98, 0.78, 0.20]
        let B = [0.25, 0.52, 0.92], G = [0.30, 0.75, 0.48]
        func option(_ label: String, _ symbol: String, _ c: [Double], _ p: Int, _ s: Int) -> ColorPersonaOption {
            var w = [0.0, 0.0, 0.0, 0.0]
            w[p] = 10; w[s] = 4
            return ColorPersonaOption(label: label, symbol: symbol, red: w[0], yellow: w[1], blue: w[2], green: w[3], rgb: c)
        }
        func question(_ p: String, _ d: String, _ opts: [ColorPersonaOption]) -> ColorPersonaQuestion {
            ColorPersonaQuestion(prompt: p, detail: d, options: opts)
        }
        return [
            question("周末终于空下来，你更想去哪？", "凭第一直觉选，不用想太久。", [
                option("live 音乐节", "bolt.fill", R, 0, 1), option("创意艺术市集", "sparkles", Y, 1, 0),
                option("安静的独立书店", "book.fill", B, 2, 3), option("郊外公园野餐", "leaf.fill", G, 3, 2)
            ]),
            question("今天挑外套，你偏爱哪个颜色？", "颜色往往比理由更诚实。", [
                option("热烈正红", "sun.max.fill", R, 0, 3), option("奶油鹅黄", "sparkles", Y, 1, 2),
                option("雾霭蓝灰", "cloud.fill", B, 2, 1), option("苔藓绿", "leaf.fill", G, 3, 0)
            ]),
            question("新项目刚启动，你通常先做什么？", "想想最接近你习惯的做法。", [
                option("立刻拉群开干", "bolt.fill", R, 0, 1), option("先在群里头脑风暴", "bubble.left.and.bubble.right.fill", Y, 1, 2),
                option("先写一份完整方案", "doc.text.fill", B, 2, 0), option("先对齐每个人的想法", "person.3.fill", G, 3, 2)
            ]),
            question("朋友形容你时，最常用哪个词？", "选那个你听到最多的。", [
                option("有冲劲", "flame.fill", R, 0, 1), option("有趣", "party.popper.fill", Y, 1, 3),
                option("靠谱", "checkmark.seal.fill", B, 2, 0), option("贴心", "heart.fill", G, 3, 1)
            ]),
            question("压力很大的一天，你怎么给自己充电？", "不必高大上，真实就好。", [
                option("跑步或撸铁出一身汗", "figure.walk", R, 0, 2), option("找朋友聊到忘乎所以", "bubble.left.fill", Y, 1, 0),
                option("一个人安静看资料", "book.fill", B, 2, 3), option("做饭或打理绿植", "leaf.fill", G, 3, 1)
            ]),
            question("如果只能保留一种能力，你会选？", "最后一题，跟着感觉走。", [
                option("决断力", "bolt.fill", R, 0, 2), option("感染力", "sparkles", Y, 1, 3),
                option("洞察力", "eye.fill", B, 2, 0), option("共情力", "heart.fill", G, 3, 1)
            ])
        ]
    }
}
