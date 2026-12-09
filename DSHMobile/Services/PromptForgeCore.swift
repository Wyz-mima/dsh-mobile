import Foundation

// MARK: - 词条分类（模块前缀 PF，避免与工程内类型重名）
enum PFCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case subject = "主体"
    case style = "风格"
    case lighting = "光照"
    case camera = "镜头"
    case quality = "画质"
    case negative = "负面词"

    var id: String { rawValue }

    /// 分类对应的系统图标名
    var symbol: String {
        switch self {
        case .subject: return "person.crop.square"
        case .style: return "paintbrush"
        case .lighting: return "sun.max"
        case .camera: return "camera.aperture"
        case .quality: return "sparkles"
        case .negative: return "hand.raised"
        }
    }

    /// 分类的中文用途说明
    var hint: String {
        switch self {
        case .subject: return "画面中的主要对象与场景"
        case .style: return "艺术风格与渲染手法"
        case .lighting: return "光线类型与氛围"
        case .camera: return "机位、镜头与景深"
        case .quality: return "画质与细节强化词"
        case .negative: return "希望画面中不要出现的元素"
        }
    }

    /// 是否为负面词分类
    var isNegative: Bool { self == .negative }
}

// MARK: - 词条模型
struct PFTerm: Codable, Identifiable, Hashable {
    /// 稳定标识，跨启动持久化使用（不使用随机 UUID，避免内置词条在重启后失配）
    var key: String
    var category: PFCategory
    /// 中文显示名
    var label: String
    /// 英文提示词片段
    var token: String
    /// 默认权重，1.0 表示不加权重语法
    var weight: Double
    /// 是否为用户自定义词条
    var isCustom: Bool

    var id: String { key }

    init(
        key: String,
        category: PFCategory,
        label: String,
        token: String,
        weight: Double = 1.0,
        isCustom: Bool = false
    ) {
        self.key = key
        self.category = category
        self.label = label
        self.token = token
        self.weight = weight
        self.isCustom = isCustom
    }

    /// 中文名 + 英文词的展示文本
    var displayText: String { "\(label)  ·  \(token)" }
}

// MARK: - 保存的提示词模板
struct PFTemplate: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var selectedKeys: [String]
    var promptText: String
    var createdAt: Date

    init(
        name: String,
        selectedKeys: [String],
        promptText: String,
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.selectedKeys = selectedKeys
        self.promptText = promptText
        self.createdAt = createdAt
    }
}

// MARK: - 提示词历史记录
struct PFHistoryItem: Codable, Identifiable, Hashable {
    var id: UUID
    var promptText: String
    var createdAt: Date

    init(promptText: String, id: UUID = UUID(), createdAt: Date = Date()) {
        self.id = id
        self.promptText = promptText
        self.createdAt = createdAt
    }
}

// MARK: - AI 润色结果
struct PFPolishResult: Identifiable {
    var id: UUID
    var text: String
    var usedFallback: Bool
    var notice: String

    init(text: String, usedFallback: Bool, notice: String) {
        self.id = UUID()
        self.text = text
        self.usedFallback = usedFallback
        self.notice = notice
    }
}

// MARK: - 本地持久化用的单一状态快照
private struct PFStoredState: Codable {
    var customTerms: [PFTerm] = []
    var templates: [PFTemplate] = []
    var history: [PFHistoryItem] = []
    var selectedKeys: [String] = []
    var weightOverrides: [String: Double] = [:]
    var lastPrompt: String = ""
}

// MARK: - 内置中英文词条库
enum PFTermLibrary {
    /// 内置词条（key 稳定，不随启动变化）
    static let builtIn: [PFTerm] = [
        // 主体
        PFTerm(key: "subject_girl", category: .subject, label: "少女", token: "portrait of a young girl"),
        PFTerm(key: "subject_boy", category: .subject, label: "少年", token: "portrait of a young man"),
        PFTerm(key: "subject_cat", category: .subject, label: "猫咪", token: "a cute cat"),
        PFTerm(key: "subject_dragon", category: .subject, label: "巨龙", token: "a majestic dragon"),
        PFTerm(key: "subject_robot", category: .subject, label: "机器人", token: "a futuristic robot"),
        PFTerm(key: "subject_castle", category: .subject, label: "城堡", token: "a medieval castle"),
        PFTerm(key: "subject_forest", category: .subject, label: "森林", token: "an enchanted forest"),
        PFTerm(key: "subject_spaceship", category: .subject, label: "宇宙飞船", token: "a sci-fi spaceship"),
        PFTerm(key: "subject_city", category: .subject, label: "霓虹城市", token: "a neon city at night"),
        PFTerm(key: "subject_flower", category: .subject, label: "花海", token: "blooming flowers"),
        // 风格
        PFTerm(key: "style_photo", category: .style, label: "写实摄影", token: "photorealistic"),
        PFTerm(key: "style_anime", category: .style, label: "动漫", token: "anime style"),
        PFTerm(key: "style_oil", category: .style, label: "油画", token: "oil painting"),
        PFTerm(key: "style_watercolor", category: .style, label: "水彩", token: "watercolor painting"),
        PFTerm(key: "style_cyber", category: .style, label: "赛博朋克", token: "cyberpunk style"),
        PFTerm(key: "style_pixel", category: .style, label: "像素艺术", token: "pixel art"),
        PFTerm(key: "style_minimal", category: .style, label: "极简主义", token: "minimalism"),
        PFTerm(key: "style_ink", category: .style, label: "国风水墨", token: "Chinese ink painting style"),
        PFTerm(key: "style_3d", category: .style, label: "3D 渲染", token: "3D render"),
        PFTerm(key: "style_cinematic", category: .style, label: "电影感", token: "cinematic"),
        // 光照
        PFTerm(key: "light_soft", category: .lighting, label: "柔光", token: "soft lighting"),
        PFTerm(key: "light_golden", category: .lighting, label: "黄金时刻", token: "golden hour lighting"),
        PFTerm(key: "light_back", category: .lighting, label: "逆光", token: "backlighting"),
        PFTerm(key: "light_neon", category: .lighting, label: "霓虹光", token: "neon lighting"),
        PFTerm(key: "light_volume", category: .lighting, label: "体积光", token: "volumetric lighting"),
        PFTerm(key: "light_studio", category: .lighting, label: "影棚光", token: "studio lighting"),
        PFTerm(key: "light_godrays", category: .lighting, label: "丁达尔光", token: "god rays"),
        PFTerm(key: "light_candle", category: .lighting, label: "烛光", token: "candlelight"),
        // 镜头
        PFTerm(key: "camera_close", category: .camera, label: "特写", token: "close-up shot"),
        PFTerm(key: "camera_wide", category: .camera, label: "广角", token: "wide-angle lens"),
        PFTerm(key: "camera_tele", category: .camera, label: "长焦", token: "telephoto lens"),
        PFTerm(key: "camera_bird", category: .camera, label: "鸟瞰", token: "bird's eye view"),
        PFTerm(key: "camera_low", category: .camera, label: "低角度", token: "low angle shot"),
        PFTerm(key: "camera_macro", category: .camera, label: "微距", token: "macro shot"),
        PFTerm(key: "camera_fisheye", category: .camera, label: "鱼眼", token: "fisheye lens"),
        PFTerm(key: "camera_dof", category: .camera, label: "浅景深", token: "shallow depth of field"),
        // 画质
        PFTerm(key: "quality_master", category: .quality, label: "杰作", token: "masterpiece"),
        PFTerm(key: "quality_best", category: .quality, label: "最高画质", token: "best quality"),
        PFTerm(key: "quality_8k", category: .quality, label: "超高清 8K", token: "ultra high definition, 8k"),
        PFTerm(key: "quality_detail", category: .quality, label: "精细细节", token: "highly detailed"),
        PFTerm(key: "quality_sharp", category: .quality, label: "锐利对焦", token: "sharp focus"),
        PFTerm(key: "quality_grade", category: .quality, label: "电影调色", token: "cinematic color grading"),
        // 负面词
        PFTerm(key: "negative_low", category: .negative, label: "低画质", token: "low quality"),
        PFTerm(key: "negative_blur", category: .negative, label: "模糊", token: "blurry"),
        PFTerm(key: "negative_deform", category: .negative, label: "畸形", token: "deformed"),
        PFTerm(key: "negative_fingers", category: .negative, label: "多余手指", token: "extra fingers"),
        PFTerm(key: "negative_watermark", category: .negative, label: "水印", token: "watermark"),
        PFTerm(key: "negative_text", category: .negative, label: "文字", token: "text"),
        PFTerm(key: "negative_noise", category: .negative, label: "噪点", token: "noise"),
        PFTerm(key: "negative_ugly", category: .negative, label: "丑陋", token: "ugly")
    ]
}

// MARK: - 核心状态与业务逻辑
final class PromptForgeCore: ObservableObject {
    @Published private(set) var customTerms: [PFTerm] = []
    @Published private(set) var templates: [PFTemplate] = []
    @Published private(set) var history: [PFHistoryItem] = []
    @Published var selectedKeys: Set<String> = []
    @Published private(set) var weightOverrides: [String: Double] = [:]
    @Published private(set) var lastPrompt: String = ""
    @Published private(set) var isPolishing: Bool = false
    @Published private(set) var usedFallback: Bool = false

    /// Documents 目录下的本地 JSON 文件地址
    private let fileURL: URL

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        if let documents = documents {
            self.fileURL = documents.appendingPathComponent("prompt_forge.json")
        } else {
            self.fileURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("prompt_forge.json")
        }
        loadState()
    }

    // MARK: - 词条查询

    /// 内置词条 + 自定义词条
    var allTerms: [PFTerm] {
        return PFTermLibrary.builtIn + customTerms
    }

    /// 指定分类下的全部词条
    func terms(for category: PFCategory) -> [PFTerm] {
        return allTerms.filter { (term: PFTerm) in term.category == category }
    }

    /// 按关键词搜索词条（匹配中文名或英文片段）
    func terms(for category: PFCategory, matching keyword: String) -> [PFTerm] {
        let source = terms(for: category)
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return source }
        return source.filter { (term: PFTerm) in
            if term.label.localizedCaseInsensitiveContains(trimmed) { return true }
            if term.token.localizedCaseInsensitiveContains(trimmed) { return true }
            return false
        }
    }

    /// 词条是否已被选中
    func isSelected(_ key: String) -> Bool {
        return selectedKeys.contains(key)
    }

    /// 词条当前权重（优先使用用户覆盖值）
    func weight(for term: PFTerm) -> Double {
        return weightOverrides[term.key] ?? term.weight
    }

    /// 勾选 / 取消勾选词条
    func toggle(key: String) {
        if selectedKeys.contains(key) {
            selectedKeys.remove(key)
        } else {
            selectedKeys.insert(key)
        }
        saveState()
    }

    /// 清空当前勾选
    func clearSelection() {
        selectedKeys.removeAll()
        saveState()
    }

    /// 设置词条权重（0.5 ~ 2.0）
    func setWeight(key: String, value: Double) {
        let clamped = min(2.0, max(0.5, value))
        weightOverrides[key] = clamped
        saveState()
    }

    /// 恢复词条默认权重
    func resetWeight(key: String) {
        weightOverrides.removeValue(forKey: key)
        saveState()
    }

    // MARK: - 提示词构建

    /// 将词条转换为带权重语法的片段
    private func weightedToken(for term: PFTerm) -> String {
        let value = weight(for: term)
        if abs(value - 1.0) < 0.001 {
            return term.token
        }
        let valueText = String(format: "%.2f", value)
        return "(" + term.token + ":" + valueText + ")"
    }

    /// 按分类顺序拼接完整提示词，负面词单独成段
    func buildPrompt() -> String {
        var positiveParts: [String] = []
        var negativeParts: [String] = []

        for category in PFCategory.allCases {
            for term in terms(for: category) where selectedKeys.contains(term.key) {
                let fragment = weightedToken(for: term)
                if category.isNegative {
                    negativeParts.append(fragment)
                } else {
                    positiveParts.append(fragment)
                }
            }
        }

        guard !positiveParts.isEmpty || !negativeParts.isEmpty else {
            return ""
        }

        var lines: [String] = []
        if !positiveParts.isEmpty {
            lines.append(positiveParts.joined(separator: ", "))
        }
        if !negativeParts.isEmpty {
            lines.append("Negative prompt: " + negativeParts.joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }

    /// 权重语法提示文案
    func weightHint() -> String {
        return "权重语法：(词语:1.20) 表示加强，(词语:0.80) 表示减弱，范围 0.50 ~ 2.00。"
    }

    /// 记录当前提示词到历史
    @discardableResult
    func recordHistory(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let item = PFHistoryItem(promptText: trimmed)
        history.insert(item, at: 0)
        if history.count > 100 {
            history = Array(history.prefix(100))
        }
        lastPrompt = trimmed
        saveState()
        return true
    }

    func deleteHistory(id: UUID) {
        history.removeAll { (item: PFHistoryItem) in item.id == id }
        saveState()
    }

    func clearHistory() {
        history.removeAll()
        saveState()
    }

    func formattedDate(_ date: Date) -> String {
        return dateFormatter.string(from: date)
    }

    // MARK: - 模板管理

    /// 用当前勾选与提示词保存模板
    @discardableResult
    func saveTemplate(name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = buildPrompt()
        guard !trimmed.isEmpty, !prompt.isEmpty else { return false }
        let template = PFTemplate(
            name: trimmed,
            selectedKeys: Array(selectedKeys),
            promptText: prompt
        )
        templates.insert(template, at: 0)
        saveState()
        return true
    }

    /// 应用模板：恢复勾选与权重不影响，仅恢复词条选择
    func applyTemplate(_ template: PFTemplate) {
        let validKeys = Set(template.selectedKeys)
        selectedKeys = validKeys
        saveState()
    }

    func renameTemplate(id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let index = templates.firstIndex(where: { (item: PFTemplate) in item.id == id }) else {
            return
        }
        templates[index].name = trimmed
        saveState()
    }

    func deleteTemplate(id: UUID) {
        templates.removeAll { (item: PFTemplate) in item.id == id }
        saveState()
    }

    // MARK: - 自定义词条

    @discardableResult
    func addCustomTerm(category: PFCategory, label: String, token: String, weight: Double) -> Bool {
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanLabel.isEmpty, !cleanToken.isEmpty else { return false }
        let key = "custom_\(UUID().uuidString)"
        let term = PFTerm(
            key: key,
            category: category,
            label: cleanLabel,
            token: cleanToken,
            weight: min(2.0, max(0.5, weight)),
            isCustom: true
        )
        customTerms.append(term)
        saveState()
        return true
    }

    func deleteCustomTerm(key: String) {
        customTerms.removeAll { (term: PFTerm) in term.key == key }
        selectedKeys.remove(key)
        weightOverrides.removeValue(forKey: key)
        saveState()
    }

    // MARK: - AI 润色（匿名接口 + 本地降级）

    /// 润色当前提示词。网络失败时自动降级为本地模板扩写，不影响主功能。
    func polishPrompt() async -> PFPolishResult {
        let base = buildPrompt()
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return PFPolishResult(
                text: base,
                usedFallback: true,
                notice: "请先勾选词条生成提示词，再进行润色"
            )
        }

        DispatchQueue.main.async {
            self.isPolishing = true
        }

        let remote = await requestRemotePolish(trimmed)
        let fallback = remote == nil
        let finalText = remote ?? localExpand(trimmed)

        DispatchQueue.main.async {
            self.isPolishing = false
            self.usedFallback = fallback
            self.recordHistory(finalText)
        }

        let notice = fallback ? "网络不可用，已自动使用本地模板扩写" : "AI 润色完成"
        return PFPolishResult(text: finalText, usedFallback: fallback, notice: notice)
    }

    /// 本地模板扩写：补充通用画质词，保证离线也有可用结果
    private func localExpand(_ prompt: String) -> String {
        var existing = prompt
        let boosters = ["masterpiece", "best quality", "highly detailed"]
        var additions: [String] = []
        for booster in boosters where !existing.localizedCaseInsensitiveContains(booster) {
            additions.append(booster)
        }
        guard !additions.isEmpty else { return prompt }

        if let range = existing.range(of: "\nNegative prompt:") {
            let positive = String(existing[..<range.lowerBound])
            let negative = String(existing[range.lowerBound...])
            let joined = (positive + ", " + additions.joined(separator: ", "))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            existing = joined + "\n" + negative.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            existing = (existing + ", " + additions.joined(separator: ", "))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return existing
    }

    /// 构造 OpenAI 兼容的请求体
    private func makeRequestBody(prompt: String) -> Data? {
        let systemText = "你是 AI 生图提示词专家。请在不改变原意的前提下润色并扩写提示词，输出英文提示词，保留负面词段落（Negative prompt: 开头）不改结构，不要解释。"
        let payload: [String: Any] = [
            "model": "free-ai",
            "messages": [
                ["role": "system", "content": systemText],
                ["role": "user", "content": prompt]
            ],
            "temperature": 0.7
        ]
        return try? JSONSerialization.data(withJSONObject: payload)
    }

    /// 调用匿名接口，失败返回 nil 由上层降级
    private func requestRemotePolish(_ prompt: String) async -> String? {
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else {
            return nil
        }
        guard let body = makeRequestBody(prompt: prompt) else {
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        request.timeoutInterval = 12

        guard let (data, response) = try? await URLSession.shared.data(for: request) else {
            return nil
        }
        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            return nil
        }
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        guard let choices = json["choices"] as? [[String: Any]],
              let firstChoice = choices.first else {
            return nil
        }
        guard let message = firstChoice["message"] as? [String: Any] else {
            return nil
        }
        guard let content = message["content"] as? String else {
            return nil
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - 私有持久化

    private func loadState() {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(PFStoredState.self, from: data) else {
            return
        }
        customTerms = decoded.customTerms
        templates = decoded.templates.sorted(by: { (a: PFTemplate, b: PFTemplate) in a.createdAt > b.createdAt })
        history = decoded.history.sorted(by: { (a: PFHistoryItem, b: PFHistoryItem) in a.createdAt > b.createdAt })
        weightOverrides = decoded.weightOverrides
        selectedKeys = Set(decoded.selectedKeys)
        lastPrompt = decoded.lastPrompt
    }

    private func saveState() {
        let state = PFStoredState(
            customTerms: customTerms,
            templates: templates,
            history: history,
            selectedKeys: Array(selectedKeys),
            weightOverrides: weightOverrides,
            lastPrompt: lastPrompt
        )
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
