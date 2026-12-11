import Foundation

// 所有类型带 CircadianLab 前缀，防止顶层符号冲突

struct CircadianLabEntry: Codable, Identifiable {
    var id: UUID
    var hour: Int
    var energy: Double
    var createdAt: Date
}

struct CircadianLabSavedState: Codable {
    var entries: [CircadianLabEntry]
    var bedTime: Double
    var wakeTime: Double
}

enum CircadianLabWindowKind: String, Codable, CaseIterable {
    case work, rest, exercise
    var displayName: String {
        switch self { case .work: return "深度工作"; case .rest: return "小憩放松"; case .exercise: return "运动锻炼" }
    }
    var icon: String {
        switch self { case .work: return "brain.head.profile"; case .rest: return "cup.and.saucer"; case .exercise: return "figure.walk" }
    }
}

struct CircadianLabWindow: Codable, Identifiable {
    var id: UUID
    var kind: CircadianLabWindowKind
    var startHour: Double
    var endHour: Double
    var title: String
    var reason: String
}

enum CircadianLabSource: String {
    case ai = "AI 个性化生成"
    case local = "本地规律生成"
}

enum CircadianLabError: Error {
    case invalidURL, badStatus, badFormat
}

private struct CircadianLabWindowDTO: Decodable {
    let kind: String
    let start: Double
    let end: Double
    let reason: String
}
private struct CircadianLabAdviceDTO: Decodable {
    let advice: String
    let windows: [CircadianLabWindowDTO]
}

@MainActor
final class CircadianLabCore: ObservableObject {
    @Published var entries: [CircadianLabEntry]
    @Published var bedTime: Double
    @Published var wakeTime: Double
    @Published var selectedHour: Double = 9
    @Published var selectedEnergy: Double = 4
    @Published var hourlyEnergy: [Double] = [Double](repeating: 0.3, count: 24)
    @Published var windows: [CircadianLabWindow] = []
    @Published var adviceText: String = ""
    @Published var adviceSource: CircadianLabSource = .local
    @Published var isLoading: Bool = false
    @Published var statusMessage: String = "记录精力或生成建议，开始了解你的生物钟"
    private static let storageKey = "CircadianLab.state.v1"
    private static let initialState = CircadianLabCore.loadState()
    init() {
        entries = CircadianLabCore.initialState.entries
        bedTime = CircadianLabCore.initialState.bedTime
        wakeTime = CircadianLabCore.initialState.wakeTime
        recomputeDistribution()
        applyLocalAdvice()
        statusMessage = "已载入示例数据，可打卡或生成个性化作息建议"
    }
    // MARK: 本地持久化
    /// 从 UserDefaults 恢复为静态默认值，避免在 init 里通过 self 改 @Published
    private static func loadState() -> CircadianLabSavedState {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(CircadianLabSavedState.self, from: data) else {
            return CircadianLabSavedState(entries: CircadianLabCore.sampleEntries(),
                                          bedTime: 23, wakeTime: 7)
        }
        return decoded
    }
    /// 首次启动的演示数据，保证零操作也有曲线可看
    private static func sampleEntries() -> [CircadianLabEntry] {
        let seed: [(Int, Double)] = [(7, 2.5), (9, 4.6), (10, 4.8), (11, 4.2),
                                    (14, 2.4), (16, 3.6), (18, 4.4), (20, 3.2), (22, 1.8)]
        return seed.enumerated().map { i, pair in
            CircadianLabEntry(id: UUID(), hour: pair.0, energy: pair.1,
                              createdAt: Date().addingTimeInterval(Double(-i) * 3600))
        }
    }
    private func persist() {
        let state = CircadianLabSavedState(entries: entries, bedTime: bedTime, wakeTime: wakeTime)
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
    // MARK: 对外入口
    func addEntry() {
        let hour = Int(selectedHour)
        var list = entries
        list.append(CircadianLabEntry(id: UUID(), hour: hour,
                                     energy: selectedEnergy, createdAt: Date()))
        entries = list
        recomputeDistribution()
        applyLocalAdvice()
        persist()
        statusMessage = "已记录 \(CircadianLabCore.hourText(hour)) 的精力：\(Int(selectedEnergy)) 分"
    }
    func updateSleep(bed: Double, wake: Double) {
        bedTime = bed
        wakeTime = wake
        recomputeDistribution()
        applyLocalAdvice()
        persist()
        statusMessage = "睡眠点已更新为 \(CircadianLabCore.hourText(Int(bed))) 入睡 / \(CircadianLabCore.hourText(Int(wake))) 起床"
    }
    func clearAll() {
        entries = []
        recomputeDistribution()
        applyLocalAdvice()
        persist()
        statusMessage = "记录已清空，当前展示通用生物钟基线"
    }
    /// 先匿名 AI，失败即降级到本地规律
    func requestAdvice() async {
        recomputeDistribution()
        isLoading = true
        statusMessage = "正在请求 AI 生成个性化作息建议…"
        do {
            let content = try await requestAIAdvice()
            let dto = try parseAdvice(from: content)
            guard !dto.windows.isEmpty else { throw CircadianLabError.badFormat }
            let mapped = dto.windows.map { window(from: $0) }
            let text = dto.advice.trimmingCharacters(in: .whitespacesAndNewlines)
            windows = mapped
            adviceText = text.isEmpty ? CircadianLabCore.fallbackAdviceText : text
            adviceSource = .ai
            statusMessage = "AI 作息建议已生成"
        } catch {
            applyLocalAdvice()
            statusMessage = "网络或解析失败，已降级为本地作息规律"
        }
        isLoading = false
    }
    // MARK: 24 小时精力分布（基线 + 打卡加权，0~1）
    private func recomputeDistribution() {
        var result = [Double](repeating: 0, count: 24)
        for hour in 0..<24 {
            let base = CircadianLabCore.baselineEnergy(for: hour, bedTime: bedTime, wakeTime: wakeTime)
            let matching = entries.filter { $0.hour == hour }
            if matching.isEmpty {
                result[hour] = base
            } else {
                let avg = matching.reduce(0.0) { $0 + $1.energy } / Double(matching.count) / 5.0; let weight = Double(matching.count) / Double(matching.count + 2)
                result[hour] = CircadianLabCore.clamped(base * (1 - weight) + avg * weight)
            }
        }
        hourlyEnergy = result
    }
    /// 通用节律基线：起床后上升、上午峰、午后低谷、傍晚次峰、夜间回落
    private static func baselineEnergy(for hour: Int, bedTime: Double, wakeTime: Double) -> Double {
        var sleep = (wakeTime - bedTime + 24).truncatingRemainder(dividingBy: 24)
        if sleep <= 0 { sleep = 8 }
        var sinceWake = Double(hour) - wakeTime
        if sinceWake < 0 { sinceWake += 24 }
        if sinceWake >= 24 - sleep { return 0.10 }
        let t = sinceWake / (24 - sleep)
        let value = 0.34 + bell(t, 0.18, 0.22) * 0.80 - bell(t, 0.42, 0.16) * 0.28
            + bell(t, 0.66, 0.26) * 0.62 - 0.12 * t
        return clamped(value)
    }
    private static func bell(_ t: Double, _ center: Double, _ width: Double) -> Double {
        let d = abs(t - center) / width
        return d >= 1 ? 0 : 1 - d * d
    }
    private static func clamped(_ value: Double) -> Double {
        if value.isNaN { return 0.3 }
        return max(0.05, min(1, value))
    }
    // MARK: 本地时间窗推导与降级
    private func deriveWindows(from dist: [Double]) -> [CircadianLabWindow] {
        func avg(_ s: Int, _ len: Int) -> Double {
            var sum = 0.0
            for i in 0..<len { sum += dist[(s + i) % 24] }
            return sum / Double(len)
        }
        var work = (start: 9, value: -1.0)
        var rest = (start: 14, value: 2.0)
        var exercise = (start: 17, value: -1.0)
        for s in 0..<24 {
            let w = avg(s, 3)
            if w > work.value { work = (s, w) }
            let r = avg(s, 2)
            if r < rest.value && r > 0.16 { rest = (s, r) }
        }
        for s in 0..<24 {
            if s < work.start + 3 && s + 2 > work.start { continue }
            let e = avg(s, 2)
            if e > exercise.value { exercise = (s, e) }
        }
        return [
            CircadianLabWindow(id: UUID(), kind: .work, startHour: Double(work.start),
                endHour: Double((work.start + 3) % 24), title: "精力峰值 · 深度工作",
                reason: "连续 3 小时平均精力最高，适合高难度专注任务"),
            CircadianLabWindow(id: UUID(), kind: .rest, startHour: Double(rest.start),
                endHour: Double((rest.start + 2) % 24), title: "午后低谷 · 小憩放松",
                reason: "精力处于清醒期低点，适合散步、闭目或轻交流"),
            CircadianLabWindow(id: UUID(), kind: .exercise, startHour: Double(exercise.start),
                endHour: Double((exercise.start + 2) % 24), title: "次高峰 · 运动锻炼",
                reason: "避开深度工作窗的较高精力段，适合中高强度运动")
        ]
    }
    private func applyLocalAdvice() {
        let local = deriveWindows(from: hourlyEnergy)
        windows = local
        adviceText = CircadianLabCore.localAdviceText(
            peak: peakHour, windows: local, bedTime: bedTime, wakeTime: wakeTime)
        adviceSource = .local
    }
    private static func localAdviceText(peak: Int, windows: [CircadianLabWindow],
                                        bedTime: Double, wakeTime: Double) -> String {
        let rest = windows.first { $0.kind == .rest }
        let restText = rest.map { "\(hourText(Int($0.startHour))) 左右" } ?? "午后"
        return "根据记录，你的精力高峰出现在 \(hourText(peak)) 前后。建议把最重要的工作放在峰值窗口，\(restText) 安排短时休息，并在 \(hourText(Int(bedTime))) 前入睡、\(hourText(Int(wakeTime))) 起床以保持节律稳定。持续打卡可让曲线更贴近真实的你。"
    }
    private static let fallbackAdviceText = "建议将高难度任务安排在上午精力高峰，午后安排短憩，傍晚进行适度运动，并保持固定的入睡与起床时间。"
    // MARK: 网络层（async/await，超时 20 秒）
    private func requestAIAdvice() async throws -> String {
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else {
            throw CircadianLabError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"; request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        let system = "你是昼夜节律与效率顾问。根据用户作息与精力分布给出个性化建议。仅输出JSON：{\"advice\":\"建议文本\",\"windows\":[{\"kind\":\"work或rest或exercise\",\"start\":9,\"end\":11,\"reason\":\"理由\"}]}，windows给三段，不要输出其它文字。"
        let dist = hourlyEnergy.enumerated()
            .map { "\($0.offset):\(Int(($0.element * 100).rounded()))" }
            .joined(separator: ",")
        let user = "起床 \(Self.formatHalf(wakeTime))，就寝 \(Self.formatHalf(bedTime))，精力峰值 \(CircadianLabCore.hourText(peakHour))。24小时精力百分比：\(dist)。请生成建议。"
        let payload: [String: Any] = [
            "model": "free-ai",
            "messages": [
                ["role": "system", "content": system], ["role": "user", "content": user]
            ],
            "temperature": 0.4
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            throw CircadianLabError.badStatus
        }
        return try extractContent(from: data)
    }
    private func extractContent(from data: Data) throws -> String {
        let obj = try JSONSerialization.jsonObject(with: data)
        guard let dict = obj as? [String: Any],
              let choices = dict["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw CircadianLabError.badFormat
        }
        if let content = message["content"] as? String, !content.isEmpty { return content }
        if let parts = message["content"] as? [[String: Any]] {
            let joined = parts.compactMap { $0["text"] as? String }.joined()
            if !joined.isEmpty { return joined }
        }
        throw CircadianLabError.badFormat
    }
    private func parseAdvice(from content: String) throws -> CircadianLabAdviceDTO {
        guard let start = content.firstIndex(of: "{"),
              let end = content.lastIndex(of: "}"), start < end,
              let data = String(content[start...end]).data(using: .utf8) else {
            throw CircadianLabError.badFormat
        }
        return try JSONDecoder().decode(CircadianLabAdviceDTO.self, from: data)
    }
    private func window(from dto: CircadianLabWindowDTO) -> CircadianLabWindow {
        let kind = CircadianLabCore.kind(from: dto.kind)
        let start = CircadianLabCore.clampedHour(dto.start)
        var end = CircadianLabCore.clampedHour(dto.end)
        if end <= start { end = (start + 2).truncatingRemainder(dividingBy: 24) }
        let reason = dto.reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return CircadianLabWindow(id: UUID(), kind: kind, startHour: start, endHour: end,
            title: "AI 建议 · \(kind.displayName)",
            reason: reason.isEmpty ? "AI 推荐时段" : reason)
    }
    // MARK: 容错映射工具
    private static func kind(from raw: String) -> CircadianLabWindowKind {
        switch raw.lowercased() {
        case "rest", "休息", "break": return .rest
        case "exercise", "运动", "sport", "workout": return .exercise
        default: return .work
        }
    }
    private static func clampedHour(_ value: Double) -> Double {
        if value.isNaN { return 0 }
        return max(0, min(23, value))
    }
    private static func formatHalf(_ value: Double) -> String {
        String(format: "%02d:%02d", Int(value), Int((value - Double(Int(value))) * 60))
    }
    static func hourText(_ hour: Int) -> String {
        String(format: "%02d:00", max(0, min(23, hour)))
    }
    var peakHour: Int {
        var best = 0
        for i in 1..<hourlyEnergy.count where hourlyEnergy[i] > hourlyEnergy[best] { best = i }
        return best
    }
}
