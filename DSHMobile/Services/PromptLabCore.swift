import Foundation
import SwiftUI

// MARK: - Prompt 实验室：模型 / 文本工具 / 持久化
// 仅依赖 Foundation。不使用任何 iOS 26 API，因此无需
// #if compiler(>=6.2) + if #available(iOS 26, *) 双保护。

/// AI 调用闭包：入参为填充后的完整 Prompt，返回模型输出。
/// @Sendable 便于在 Task 中调用；Swift 5.9 下并发检查为警告而非错误。
typealias PromptLabAIHandler = @Sendable (String) async -> String

// MARK: - 模板模型（Identifiable / Codable）
struct PromptLabTemplate: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var body: String
    var category: String
    var updatedAt: Date

    init(id: UUID = UUID(),
         title: String = "新模板",
         body: String = "",
         category: String = "通用",
         updatedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.body = body
        self.category = category
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, title, body, category, updatedAt
    }

    // 容错解码：旧数据缺字段也不崩溃
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        title = (try? c.decode(String.self, forKey: .title)) ?? "新模板"
        body = (try? c.decode(String.self, forKey: .body)) ?? ""
        category = (try? c.decode(String.self, forKey: .category)) ?? "通用"
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
    }
}

extension PromptLabTemplate {
    /// 内置模板：正文含 {{变量}} 占位符，使用固定 UUID 便于去重
    static let builtins: [PromptLabTemplate] = {
        let fid = { (s: String) in UUID(uuidString: s) ?? UUID() }
        return [
            PromptLabTemplate(
                id: fid("C1000000-0000-4000-8000-000000000001"),
                title: "代码审查助手",
                body: "请以资深工程师视角审查下面的 {{语言}} 代码，重点关注健壮性、边界条件和可读性。\n\n代码：\n{{代码}}\n\n请按「发现的问题 / 修改建议 / 总体评价」三部分输出。",
                category: "研发"),
            PromptLabTemplate(
                id: fid("C1000000-0000-4000-8000-000000000002"),
                title: "推广文案生成",
                body: "请为「{{产品}}」写一段面向 {{人群}} 的中文推广文案，突出 {{卖点}}，语气亲切自然，控制在 120 字以内。",
                category: "运营"),
            PromptLabTemplate(
                id: fid("C1000000-0000-4000-8000-000000000003"),
                title: "会议纪要整理",
                body: "请把下面的会议记录整理成结构化纪要，主持人是 {{主持人}}，日期为 {{日期}}。\n\n原始记录：\n{{记录}}\n\n输出「结论 / 待办 / 风险」三栏。",
                category: "办公")
        ]
    }()
}

// MARK: - 占位符提取与填充
enum PromptLabText {
    // 普通字符串字面量，避免 #"..."# 与模板 {{}} 混用导致的括号平衡问题
    private static let pattern = "\\{\\{\\s*([^{}]+?)\\s*\\}\\}"

    /// 按出现顺序提取唯一变量名，兼容 {{变量}} / {{ 变量 }}
    static func placeholders(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var seen = Set<String>()
        var result: [String] = []
        for m in matches {
            guard m.numberOfRanges >= 2 else { continue }
            let r = m.range(at: 1)
            guard r.location != NSNotFound else { continue }
            let key = ns.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty, seen.insert(key).inserted { result.append(key) }
        }
        return result
    }

    /// 用 values 替换占位符；未提供值的变量保留原样，便于发现漏填
    static func fill(_ template: String, values: [String: String]) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return template }
        let ns = template as NSString
        var out = ""
        var cursor = 0
        for m in regex.matches(in: template, range: NSRange(location: 0, length: ns.length)) {
            guard m.numberOfRanges >= 2 else { continue }
            let full = m.range(at: 0)
            guard full.location != NSNotFound, full.location >= cursor else { continue }
            let key = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            out += ns.substring(with: NSRange(location: cursor, length: full.location - cursor))
            out += values[key] ?? "{{\(key)}}"
            cursor = full.location + full.length
        }
        out += ns.substring(from: cursor)
        return out
    }
}

// MARK: - 默认本地示例输出（未注入真实 AI 时使用）
enum PromptLabLocalEngine {
    static let sample: PromptLabAIHandler = { prompt in
        try? await Task.sleep(nanoseconds: 120_000_000)
        let brief = prompt.count > 90 ? String(prompt.prefix(90)) + "…" : prompt
        return "【本地示例输出】\n已收到指令：\n\(brief)\n\n"
            + "1. 结构清晰，目标明确；\n"
            + "2. 建议补充边界条件与失败路径；\n"
            + "3. 可进一步压缩冗余表述。\n\n"
            + "（接入真实 AI 时，在初始化时注入 handlerA / handlerB。）"
    }
}

// MARK: - 版本历史记录
struct PromptLabRecord: Identifiable, Codable, Hashable {
    let id: UUID
    var templateTitle: String
    var promptA: String
    var promptB: String
    var outputA: String
    var outputB: String
    var ratingA: Int
    var ratingB: Int
    var noteA: String
    var noteB: String
    var chosen: String
    var createdAt: Date

    init(id: UUID = UUID(),
         templateTitle: String = "",
         promptA: String = "", promptB: String = "",
         outputA: String = "", outputB: String = "",
         ratingA: Int = 0, ratingB: Int = 0,
         noteA: String = "", noteB: String = "",
         chosen: String = "", createdAt: Date = Date()) {
        self.id = id
        self.templateTitle = templateTitle
        self.promptA = promptA
        self.promptB = promptB
        self.outputA = outputA
        self.outputB = outputB
        self.ratingA = ratingA
        self.ratingB = ratingB
        self.noteA = noteA
        self.noteB = noteB
        self.chosen = chosen
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, templateTitle, promptA, promptB, outputA, outputB
        case ratingA, ratingB, noteA, noteB, chosen, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        templateTitle = (try? c.decode(String.self, forKey: .templateTitle)) ?? ""
        promptA = (try? c.decode(String.self, forKey: .promptA)) ?? ""
        promptB = (try? c.decode(String.self, forKey: .promptB)) ?? ""
        outputA = (try? c.decode(String.self, forKey: .outputA)) ?? ""
        outputB = (try? c.decode(String.self, forKey: .outputB)) ?? ""
        ratingA = (try? c.decode(Int.self, forKey: .ratingA)) ?? 0
        ratingB = (try? c.decode(Int.self, forKey: .ratingB)) ?? 0
        noteA = (try? c.decode(String.self, forKey: .noteA)) ?? ""
        noteB = (try? c.decode(String.self, forKey: .noteB)) ?? ""
        chosen = (try? c.decode(String.self, forKey: .chosen)) ?? ""
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
    }
}

// MARK: - UserDefaults 持久化（独立 key，不碰 AppSettings）
@MainActor
final class PromptLabStore: ObservableObject {
    static let shared = PromptLabStore()

    @Published var templates: [PromptLabTemplate] = []
    @Published var records: [PromptLabRecord] = []

    private let templatesKey = "dsh_prompt_lab_templates_v1"
    private let recordsKey = "dsh_prompt_lab_records_v1"

    private init() {
        let ud = UserDefaults.standard
        if let data = ud.data(forKey: templatesKey),
           let decoded = try? JSONDecoder().decode([PromptLabTemplate].self, from: data) {
            templates = decoded
        } else {
            templates = PromptLabTemplate.builtins
            saveTemplates()
        }
        if let data = ud.data(forKey: recordsKey),
           let decoded = try? JSONDecoder().decode([PromptLabRecord].self, from: data) {
            records = decoded
        }
    }

    private func saveTemplates() {
        UserDefaults.standard.set(try? JSONEncoder().encode(templates), forKey: templatesKey)
    }

    private func saveRecords() {
        UserDefaults.standard.set(try? JSONEncoder().encode(records), forKey: recordsKey)
    }

    func upsert(_ template: PromptLabTemplate) {
        var copy = template
        copy.updatedAt = Date()
        if let i = templates.firstIndex(where: { $0.id == copy.id }) {
            templates[i] = copy
        } else {
            templates.insert(copy, at: 0)
        }
        saveTemplates()
    }

    func deleteTemplate(_ id: UUID) {
        templates.removeAll { $0.id == id }
        saveTemplates()
    }

    func restoreBuiltins() {
        for t in PromptLabTemplate.builtins where !templates.contains(where: { $0.id == t.id }) {
            templates.append(t)
        }
        saveTemplates()
    }

    func addRecord(_ record: PromptLabRecord) {
        records.insert(record, at: 0)
        saveRecords()
    }

    func deleteRecord(_ id: UUID) {
        records.removeAll { $0.id == id }
        saveRecords()
    }

    func clearRecords() {
        records.removeAll()
        saveRecords()
    }
}

// MARK: - 版本历史（放在 Core 以控制视图文件行数）
@MainActor
struct PromptLabHistorySheet: View {
    @ObservedObject var store: PromptLabStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if store.records.isEmpty {
                    Text("暂无对比记录。运行 A / B 版本后点击「保存对比记录」即可在此查看。")
                        .font(.caption).foregroundStyle(.secondary).padding(.vertical, 8)
                }
                ForEach(store.records) { r in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(r.templateTitle).font(.subheadline.weight(.semibold)); Spacer()
                            Text(r.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                        }
                        Text("采用 \(r.chosen.isEmpty ? "A（默认）" : r.chosen) · 评分 A \(r.ratingA)/5 · B \(r.ratingB)/5")
                            .font(.caption).foregroundStyle(.secondary)
                        if !r.noteA.isEmpty { Text("A 备注：\(r.noteA)").font(.caption2) }
                        if !r.noteB.isEmpty { Text("B 备注：\(r.noteB)").font(.caption2) }
                    }.padding(.vertical, 4)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { store.deleteRecord(r.id) } label: { Label("删除", systemImage: "trash") }
                    }
                }
            }
            .navigationTitle("版本历史").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("完成") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { Button("清空", role: .destructive) { store.clearRecords() } }
            }
        }
    }
}
