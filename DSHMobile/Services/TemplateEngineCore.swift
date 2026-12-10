import Foundation
import Combine

// MARK: - 枚举与数据模型（全部带 TemplateEngine 前缀，避免全局命名冲突）

/// 变量类型：决定渲染时如何格式化取值。
enum TemplateEngineVariableType: String, Codable, CaseIterable, Identifiable {
    case text
    case date
    case number

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .text: return "文本"
        case .date: return "日期"
        case .number: return "数字"
        }
    }
}

/// 变量表中的一条变量定义。
struct TemplateEngineVariable: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var type: TemplateEngineVariableType
    var defaultValue: String
    var note: String

    init(id: UUID = UUID(),
         name: String,
         type: TemplateEngineVariableType = .text,
         defaultValue: String = "",
         note: String = "") {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.type = type
        self.defaultValue = defaultValue
        self.note = note
    }
}

/// 一个可复用文本模板。body 中用 {{变量名}} 表示占位符。
struct TemplateEngineTemplate: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var body: String
    var category: String
    var variables: [TemplateEngineVariable]
    var updatedAt: Date

    init(id: UUID = UUID(),
         name: String,
         body: String,
         category: String = "通用",
         variables: [TemplateEngineVariable] = [],
         updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.body = body
        self.category = category
        self.variables = variables
        self.updatedAt = updatedAt
    }

    var preview: String {
        let flat = body.replacingOccurrences(of: "\n", with: " ")
        return flat.count > 64 ? String(flat.prefix(64)) + "…" : flat
    }
}

/// 一次渲染的历史记录。保存变量快照，便于日后重新载入。
struct TemplateEngineRenderRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let templateID: UUID
    let templateName: String
    let output: String
    let values: [String: String]
    let createdAt: Date
    let missingCount: Int

    init(id: UUID = UUID(),
         templateID: UUID,
         templateName: String,
         output: String,
         values: [String: String],
         createdAt: Date = Date(),
         missingCount: Int = 0) {
        self.id = id
        self.templateID = templateID
        self.templateName = templateName
        self.output = output
        self.values = values
        self.createdAt = createdAt
        self.missingCount = missingCount
    }
}

// MARK: - 核心逻辑

/// 动态模板引擎核心：纯本地实现，UserDefaults 持久化；可选匿名 API 生成模板，失败自动降级。
final class TemplateEngineCore: ObservableObject {

    static let shared = TemplateEngineCore()

    // MARK: @Published 状态

    @Published var templates: [TemplateEngineTemplate] = []
    @Published var currentTemplateID: UUID?
    @Published var values: [String: String] = [:]
    @Published var history: [TemplateEngineRenderRecord] = []
    @Published var renderedOutput: String = ""
    @Published var missingVariables: [String] = []
    @Published var searchText: String = ""
    @Published var selectedCategory: String = "全部"
    @Published var statusMessage: String = "创建模板，定义变量，一键渲染"
    @Published var isGenerating: Bool = false

    // MARK: 持久化

    private let defaults = UserDefaults.standard
    private let templatesKey = "TemplateEngine.templates.v1"
    private let historyKey = "TemplateEngine.history.v1"
    private let sessionKey = "TemplateEngine.session.v1"
    private let seededKey = "TemplateEngine.seeded.v1"

    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    private init() {
        loadAll()
        if currentTemplateID == nil {
            currentTemplateID = templates.first?.id
        }
        refreshMissing()
    }

    // MARK: - 存取

    private func loadAll() {
        if let data = defaults.data(forKey: templatesKey),
           let decoded = try? decoder.decode([TemplateEngineTemplate].self, from: data) {
            templates = decoded
        } else if !defaults.bool(forKey: seededKey) {
            seedTemplates()
            defaults.set(true, forKey: seededKey)
        }

        if let data = defaults.data(forKey: historyKey),
           let decoded = try? decoder.decode([TemplateEngineRenderRecord].self, from: data) {
            history = decoded
        }

        if let data = defaults.data(forKey: sessionKey),
           let dict = try? decoder.decode([String: String].self, from: data) {
            values = dict
            if let idString = dict["__currentTemplateID"],
               let uuid = UUID(uuidString: idString),
               templates.contains(where: { $0.id == uuid }) {
                currentTemplateID = uuid
            }
        }
    }

    private func saveTemplates() {
        guard let data = try? encoder.encode(templates) else { return }
        defaults.set(data, forKey: templatesKey)
    }

    private func saveHistory() {
        guard let data = try? encoder.encode(history) else { return }
        defaults.set(data, forKey: historyKey)
    }

    private func saveSession() {
        var dict = values
        if let id = currentTemplateID { dict["__currentTemplateID"] = id.uuidString }
        guard let data = try? encoder.encode(dict) else { return }
        defaults.set(data, forKey: sessionKey)
    }

    /// 首次启动时植入几个可直接体验的示例模板。
    private func seedTemplates() {
        let meeting = TemplateEngineTemplate(
            name: "会议通知",
            body: "各位同事：\n\n兹定于 {{时间}} 在 {{地点}} 召开 {{会议主题}} 会议，请相关人员准时参加。\n\n如有疑问，请联系 {{联系人}}。",
            category: "通知",
            variables: [
                TemplateEngineVariable(name: "时间", type: .date, defaultValue: "今天"),
                TemplateEngineVariable(name: "地点", defaultValue: "三号会议室"),
                TemplateEngineVariable(name: "会议主题", defaultValue: "项目进度同步"),
                TemplateEngineVariable(name: "联系人", defaultValue: "行政部")
            ]
        )
        let email = TemplateEngineTemplate(
            name: "客户跟进邮件",
            body: "尊敬的 {{客户姓名}}：\n\n您好！感谢您在 {{日期}} 关注 {{产品名称}}。\n我们已收到您的咨询，将于 {{时间}} 由 {{署名}} 与您联系。\n\n顺颂商祺",
            category: "商务",
            variables: [
                TemplateEngineVariable(name: "客户姓名", defaultValue: "王先生"),
                TemplateEngineVariable(name: "日期", type: .date, defaultValue: "今天"),
                TemplateEngineVariable(name: "产品名称", defaultValue: "DSHMobile"),
                TemplateEngineVariable(name: "时间", defaultValue: "工作日上午"),
                TemplateEngineVariable(name: "署名", defaultValue: "销售部")
            ]
        )
        let weekly = TemplateEngineTemplate(
            name: "工作周报",
            body: "{{姓名}} 工作周报（{{日期}}）\n\n本周完成：{{本周完成}}\n遇到问题：{{遇到问题}}\n下周计划：{{下周计划}}\n\n完成情况：{{完成率}}%",
            category: "工作",
            variables: [
                TemplateEngineVariable(name: "姓名", defaultValue: "我"),
                TemplateEngineVariable(name: "日期", type: .date, defaultValue: "今天"),
                TemplateEngineVariable(name: "本周完成", defaultValue: ""),
                TemplateEngineVariable(name: "遇到问题", defaultValue: "无"),
                TemplateEngineVariable(name: "下周计划", defaultValue: ""),
                TemplateEngineVariable(name: "完成率", type: .number, defaultValue: "100")
            ]
        )
        let leave = TemplateEngineTemplate(
            name: "请假申请",
            body: "请假申请\n\n本人 {{姓名}} 因 {{事由}}，申请于 {{日期}} 请假 {{天数}} 天，恳请批准。\n\n申请人：{{姓名}}",
            category: "生活",
            variables: [
                TemplateEngineVariable(name: "姓名", defaultValue: "我"),
                TemplateEngineVariable(name: "事由", defaultValue: "个人事务"),
                TemplateEngineVariable(name: "日期", type: .date, defaultValue: "今天"),
                TemplateEngineVariable(name: "天数", type: .number, defaultValue: "1")
            ]
        )
        templates = [meeting, email, weekly, leave]
        for template in templates {
            for variable in template.variables where values[variable.name] == nil {
                values[variable.name] = variable.defaultValue
            }
        }
        saveTemplates()
        saveSession()
    }

    // MARK: - 查询

    var currentTemplate: TemplateEngineTemplate? {
        templates.first { $0.id == currentTemplateID }
    }

    func template(withID id: UUID) -> TemplateEngineTemplate? {
        templates.first { $0.id == id }
    }

    func allCategories() -> [String] {
        var set = Set<String>(["通用"])
        for template in templates { set.insert(template.category) }
        return ["全部"] + set.sorted()
    }

    func filteredTemplates() -> [TemplateEngineTemplate] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return templates.filter { template in
            let categoryOK = selectedCategory == "全部" || template.category == selectedCategory
            let hit = query.isEmpty
                || template.name.lowercased().contains(query)
                || template.body.lowercased().contains(query)
                || template.category.lowercased().contains(query)
            return categoryOK && hit
        }
    }

    // MARK: - 占位符检测与格式化

    /// 用正则检测 {{...}} 占位符，按出现顺序返回去重后的变量名。
    func detectVariables(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: "\\{\\{([^{}]*)\\}\\}", options: []) else {
            return []
        }
        let matches = regex.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text))
        var result: [String] = []
        for match in matches {
            guard let range = Range(match.range(at: 1), in: text) else { continue }
            let name = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty && !result.contains(name) { result.append(name) }
        }
        return result
    }

    private func guessType(for name: String) -> TemplateEngineVariableType {
        let lower = name.lowercased()
        if lower.contains("date") || lower.contains("time") || name.contains("日期") || name.contains("时间") {
            return .date
        }
        if lower.contains("num") || lower.contains("amount") || lower.contains("count")
            || name.contains("数量") || name.contains("金额") || name.contains("费用")
            || name.contains("天数") || name.contains("率") || name.contains("岁") {
            return .number
        }
        return .text
    }

    private func guessDefault(for type: TemplateEngineVariableType) -> String {
        switch type {
        case .date: return todayString()
        case .number: return "0"
        case .text: return ""
        }
    }

    func buildVariables(from body: String) -> [TemplateEngineVariable] {
        detectVariables(in: body).map { name in
            let type = guessType(for: name)
            return TemplateEngineVariable(name: name, type: type, defaultValue: guessDefault(for: type))
        }
    }

    private func todayString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    func formatTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private func formattedValue(_ raw: String, type: TemplateEngineVariableType) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch type {
        case .text:
            return value
        case .date:
            if value == "今天" || value.lowercased() == "today" { return todayString() }
            return value
        case .number:
            if let number = Double(value) { return String(format: "%g", number) }
            return value
        }
    }

    /// 核心渲染：反向替换每个占位符区间，缺失变量以【未填:xxx】标记。
    private func renderText(_ body: String,
                            values: [String: String],
                            types: [String: TemplateEngineVariableType]) -> (text: String, missing: [String]) {
        var output = body
        var missing: [String] = []

        for name in detectVariables(in: body) {
            let value = (values[name] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty && !missing.contains(name) { missing.append(name) }
        }

        guard let regex = try? NSRegularExpression(pattern: "\\{\\{([^{}]*)\\}\\}", options: []) else {
            return (output, missing)
        }
        let matches = regex.matches(in: body, options: [], range: NSRange(body.startIndex..., in: body))
        for match in matches.reversed() {
            guard let fullRange = Range(match.range, in: body),
                  let innerRange = Range(match.range(at: 1), in: body) else { continue }
            let key = String(body[innerRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let replacement: String
            if let raw = values[key] {
                replacement = formattedValue(raw, type: types[key] ?? .text)
            } else {
                replacement = "【未填:\(key)】"
            }
            output.replaceSubrange(fullRange, with: replacement)
        }
        return (output, missing)
    }

    private func typeMap(for template: TemplateEngineTemplate) -> [String: TemplateEngineVariableType] {
        var map: [String: TemplateEngineVariableType] = [:]
        for variable in template.variables { map[variable.name] = variable.type }
        return map
    }

    /// 根据当前正文与取值刷新缺失变量高亮数据。
    func refreshMissing() {
        guard let template = currentTemplate else {
            missingVariables = []
            return
        }
        let result = renderText(template.body, values: values, types: typeMap(for: template))
        missingVariables = result.missing
    }

    // MARK: - 模板增删改

    func selectTemplate(_ template: TemplateEngineTemplate) {
        currentTemplateID = template.id
        saveSession()
        refreshMissing()
        statusMessage = "已切换到「\(template.name)」"
    }

    func createTemplate(name: String, body: String, category: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let template = TemplateEngineTemplate(
            name: trimmedName.isEmpty ? "未命名模板" : trimmedName,
            body: body,
            category: category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "通用" : category,
            variables: buildVariables(from: body)
        )
        templates.insert(template, at: 0)
        currentTemplateID = template.id
        for variable in template.variables where values[variable.name] == nil {
            values[variable.name] = variable.defaultValue
        }
        saveTemplates()
        saveSession()
        refreshMissing()
        statusMessage = "模板「\(template.name)」已创建"
    }

    func duplicateTemplate(_ template: TemplateEngineTemplate) {
        let copy = TemplateEngineTemplate(
            name: template.name + " 副本",
            body: template.body,
            category: template.category,
            variables: template.variables,
            updatedAt: Date()
        )
        templates.insert(copy, at: 0)
        currentTemplateID = copy.id
        saveTemplates()
        saveSession()
        refreshMissing()
        statusMessage = "已复制模板"
    }

    func deleteTemplate(_ template: TemplateEngineTemplate) {
        templates.removeAll { $0.id == template.id }
        if currentTemplateID == template.id { currentTemplateID = templates.first?.id }
        saveTemplates()
        saveSession()
        refreshMissing()
        statusMessage = "模板已删除"
    }

    func updateCurrentName(_ name: String) {
        guard let id = currentTemplateID,
              let index = templates.firstIndex(where: { $0.id == id }) else { return }
        templates[index].name = name
        templates[index].updatedAt = Date()
        saveTemplates()
    }

    func updateCurrentCategory(_ category: String) {
        guard let id = currentTemplateID,
              let index = templates.firstIndex(where: { $0.id == id }) else { return }
        templates[index].category = category
        templates[index].updatedAt = Date()
        saveTemplates()
    }

    func updateCurrentBody(_ body: String) {
        guard let id = currentTemplateID,
              let index = templates.firstIndex(where: { $0.id == id }) else { return }
        templates[index].body = body
        templates[index].updatedAt = Date()
        saveTemplates()
        refreshMissing()
    }

    // MARK: - 变量表维护

    func addVariable(name: String, type: TemplateEngineVariableType, defaultValue: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let id = currentTemplateID,
              let index = templates.firstIndex(where: { $0.id == id }) else { return }
        guard !templates[index].variables.contains(where: { $0.name == trimmed }) else {
            statusMessage = "变量 \(trimmed) 已存在"
            return
        }
        let variable = TemplateEngineVariable(name: trimmed, type: type, defaultValue: defaultValue)
        templates[index].variables.append(variable)
        templates[index].updatedAt = Date()
        if values[trimmed] == nil { values[trimmed] = defaultValue }
        saveTemplates()
        saveSession()
        refreshMissing()
        statusMessage = "已添加变量 \(trimmed)"
    }

    func removeVariable(id: UUID) {
        guard let template = currentTemplate,
              let index = templates.firstIndex(where: { $0.id == template.id }) else { return }
        if let variable = templates[index].variables.first(where: { $0.id == id }) {
            templates[index].variables.removeAll { $0.id == id }
            values.removeValue(forKey: variable.name)
        }
        templates[index].updatedAt = Date()
        saveTemplates()
        saveSession()
        refreshMissing()
        statusMessage = "已移除变量"
    }

    func renameVariable(id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let template = currentTemplate,
              let index = templates.firstIndex(where: { $0.id == template.id }),
              let varIndex = templates[index].variables.firstIndex(where: { $0.id == id }) else { return }
        let oldName = templates[index].variables[varIndex].name
        guard oldName != trimmed else { return }
        guard !templates[index].variables.contains(where: { $0.name == trimmed }) else {
            statusMessage = "变量名 \(trimmed) 重复"
            return
        }
        templates[index].variables[varIndex].name = trimmed
        if let value = values[oldName] {
            values[trimmed] = value
            values.removeValue(forKey: oldName)
        }
        templates[index].updatedAt = Date()
        saveTemplates()
        saveSession()
        refreshMissing()
    }

    func updateVariableType(id: UUID, type: TemplateEngineVariableType) {
        guard let template = currentTemplate,
              let index = templates.firstIndex(where: { $0.id == template.id }),
              let varIndex = templates[index].variables.firstIndex(where: { $0.id == id }) else { return }
        templates[index].variables[varIndex].type = type
        templates[index].updatedAt = Date()
        saveTemplates()
        refreshMissing()
    }

    func updateVariableDefault(id: UUID, defaultValue: String) {
        guard let template = currentTemplate,
              let index = templates.firstIndex(where: { $0.id == template.id }),
              let varIndex = templates[index].variables.firstIndex(where: { $0.id == id }) else { return }
        templates[index].variables[varIndex].defaultValue = defaultValue
        templates[index].updatedAt = Date()
        saveTemplates()
    }

    /// 自动把正文中尚未登记到变量表的占位符补齐。
    func autoFillDetectedVariables() {
        guard let template = currentTemplate,
              let index = templates.firstIndex(where: { $0.id == template.id }) else { return }
        let existing = Set(template.variables.map { $0.name })
        var added = 0
        for name in detectVariables(in: template.body) where !existing.contains(name) {
            let type = guessType(for: name)
            templates[index].variables.append(
                TemplateEngineVariable(name: name, type: type, defaultValue: guessDefault(for: type))
            )
            if values[name] == nil { values[name] = guessDefault(for: type) }
            added += 1
        }
        if added > 0 {
            templates[index].updatedAt = Date()
            saveTemplates()
            saveSession()
            refreshMissing()
            statusMessage = "已自动补全 \(added) 个变量"
        } else {
            statusMessage = "变量表已覆盖全部占位符"
        }
    }

    // MARK: - 取值

    func setVariableValue(name: String, value: String) {
        values[name] = value
        saveSession()
        refreshMissing()
    }

    func clearValues() {
        guard let template = currentTemplate else { return }
        for variable in template.variables { values[variable.name] = variable.defaultValue }
        saveSession()
        refreshMissing()
        statusMessage = "已重置为默认值"
    }

    // MARK: - 渲染与历史

    func render() {
        guard let template = currentTemplate else {
            renderedOutput = ""
            statusMessage = "请先选择模板"
            return
        }
        let result = renderText(template.body, values: values, types: typeMap(for: template))
        renderedOutput = result.text
        missingVariables = result.missing
        let record = TemplateEngineRenderRecord(
            templateID: template.id,
            templateName: template.name,
            output: result.text,
            values: values,
            missingCount: result.missing.count
        )
        history.insert(record, at: 0)
        saveHistory()
        statusMessage = result.missing.isEmpty
            ? "渲染完成，已存入历史"
            : "渲染完成，但有 \(result.missing.count) 个变量未填写"
    }

    /// 批量渲染：每行一条记录，以 | 分隔各变量取值，顺序与占位符检测顺序一致。
    func batchRender(lines: String) {
        guard let template = currentTemplate else {
            statusMessage = "请先选择模板"
            return
        }
        let rows = lines.split(separator: "\n")
            .map { String($0) }
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !rows.isEmpty else {
            statusMessage = "请先输入批量数据"
            return
        }
        let names = detectVariables(in: template.body)
        let types = typeMap(for: template)
        var added = 0
        for row in rows {
            let columns = row.split(separator: "|").map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            var snapshot: [String: String] = [:]
            for (index, name) in names.enumerated() {
                snapshot[name] = index < columns.count ? columns[index] : ""
            }
            let result = renderText(template.body, values: snapshot, types: types)
            let record = TemplateEngineRenderRecord(
                templateID: template.id,
                templateName: template.name,
                output: result.text,
                values: snapshot,
                missingCount: result.missing.count
            )
            history.insert(record, at: 0)
            added += 1
        }
        saveHistory()
        statusMessage = "批量渲染 \(added) 条，已存入历史"
    }

    func removeRecord(_ record: TemplateEngineRenderRecord) {
        history.removeAll { $0.id == record.id }
        saveHistory()
        statusMessage = "已删除该条历史"
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
        renderedOutput = ""
        statusMessage = "渲染历史已清空"
    }

    /// 把历史记录里的变量快照重新载入到当前取值。
    func loadRecord(_ record: TemplateEngineRenderRecord) {
        values = record.values
        if let template = template(withID: record.templateID) { currentTemplateID = template.id }
        renderedOutput = record.output
        saveSession()
        refreshMissing()
        statusMessage = "已载入该次渲染的变量"
    }

    func exportAllText() -> String {
        guard !history.isEmpty else { return "DSHMobile 动态模板引擎 · 暂无渲染历史" }
        var lines: [String] = [
            "DSHMobile 动态模板引擎 · 渲染历史导出",
            "共 \(history.count) 条",
            ""
        ]
        for (index, record) in history.enumerated() {
            lines.append("【\(index + 1)】\(record.templateName) · \(formatTimestamp(record.createdAt))")
            if record.missingCount > 0 { lines.append("提示：缺失 \(record.missingCount) 个变量") }
            lines.append(record.output)
            lines.append("——————————————")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - 可选匿名 AI 生成（失败自动本地降级）

    /// 请求匿名 API 生成带 {{变量}} 的模板正文；任何失败都用本地规则生成，不崩不卡。
    func generateTemplate(from description: String,
                          completion: @escaping (TemplateEngineTemplate) -> Void) {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(localMockTemplate(from: "通用模板"))
            return
        }
        isGenerating = true
        statusMessage = "正在请求匿名 AI 生成模板…"

        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else {
            isGenerating = false
            completion(localMockTemplate(from: trimmed))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 8

        let payload: [String: Any] = [
            "model": "free-ai",
            "messages": [
                ["role": "system", "content": "你是中文文本模板助手。只输出带有 {{变量}} 占位符的纯文本模板正文，不要解释、不要标题、不要代码块。"],
                ["role": "user", "content": trimmed]
            ]
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
            isGenerating = false
            completion(localMockTemplate(from: trimmed))
            return
        }
        request.httpBody = body

        URLSession.shared.dataTask(with: request) { data, _, error in
            var content: String?
            if error == nil, let data = data,
               let json = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any],
               let choices = json["choices"] as? [[String: Any]],
               let first = choices.first,
               let message = first["message"] as? [String: Any],
               let text = message["content"] as? String {
                content = text
            }
            let cleaned = content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let template = cleaned.isEmpty
                ? self.localMockTemplate(from: trimmed)
                : self.templateFromAIText(cleaned, description: trimmed)
            DispatchQueue.main.async {
                self.isGenerating = false
                self.statusMessage = cleaned.isEmpty ? "AI 不可用，已用本地规则生成" : "AI 模板已生成"
                completion(template)
            }
        }.resume()
    }

    private func templateFromAIText(_ text: String, description: String) -> TemplateEngineTemplate {
        var body = text
        if body.contains("```") { body = body.replacingOccurrences(of: "```", with: "") }
        let name = String(description.prefix(10))
        return TemplateEngineTemplate(
            name: name.isEmpty ? "AI 模板" : name,
            body: body,
            category: "AI生成",
            variables: buildVariables(from: body)
        )
    }

    /// 本地规则生成的兜底模板，供 AI 失败或用户主动点击“本地示例”时使用。
    func localMockTemplate(from description: String) -> TemplateEngineTemplate {
        let body: String
        if description.contains("邮件") || description.contains("客户") {
            body = "尊敬的{{客户姓名}}：\n\n您好！感谢您在{{日期}}关注{{产品名称}}。我们将于{{时间}}由{{署名}}与您联系，请保持电话畅通。\n\n顺颂商祺"
        } else if description.contains("会议") || description.contains("通知") {
            body = "通知\n\n各位同事：\n兹定于{{时间}}于{{地点}}举行{{会议主题}}会议，请准时参加。\n联系人：{{联系人}}"
        } else if description.contains("周报") || description.contains("汇报") {
            body = "{{姓名}} 的工作周报（{{日期}}）\n\n本周完成：{{本周完成}}\n遇到问题：{{遇到问题}}\n下周计划：{{下周计划}}"
        } else if description.contains("请假") {
            body = "请假申请\n\n本人{{姓名}}因{{事由}}，申请于{{日期}}请假{{天数}}天，恳请批准。\n申请人：{{姓名}}"
        } else {
            body = "{{标题}}\n\n{{收件人}}：\n\n{{正文}}\n\n落款：{{署名}}\n日期：{{日期}}"
        }
        let name = String(description.prefix(10))
        return TemplateEngineTemplate(
            name: name.isEmpty ? "AI 模板" : name,
            body: body,
            category: "AI生成",
            variables: buildVariables(from: body)
        )
    }
}
