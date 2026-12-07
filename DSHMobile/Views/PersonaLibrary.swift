import Foundation
import SwiftUI

// MARK: - 角色模板（Codable，老数据升级不丢）
struct PersonaTemplate: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var icon: String        // SF Symbol 名，留空时用默认图标
    var prompt: String      // 作为 system prompt 注入
    var builtin: Bool       // 是否为内置预设（仅用于 UI 标记）
    var createdAt: Date

    init(id: UUID = UUID(), name: String = "新角色", icon: String = "person.crop.circle",
         prompt: String = "", builtin: Bool = false, createdAt: Date = Date()) {
        self.id = id
        self.name = name.isEmpty ? "新角色" : name
        self.icon = icon.isEmpty ? "person.crop.circle" : icon
        self.prompt = prompt
        self.builtin = builtin
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey { case id, name, icon, prompt, builtin, createdAt }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? "新角色"
        icon = (try? c.decode(String.self, forKey: .icon)) ?? "person.crop.circle"
        prompt = (try? c.decode(String.self, forKey: .prompt)) ?? ""
        builtin = (try? c.decode(Bool.self, forKey: .builtin)) ?? false
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
    }

    // 内置四角色：固定 UUID，升级/恢复时身份稳定
    private static func fixedID(_ s: String) -> UUID { UUID(uuidString: s) ?? UUID() }

    static let builtins: [PersonaTemplate] = [
        PersonaTemplate(
            id: fixedID("A1000000-0000-4000-8000-000000000001"),
            name: "代码助手", icon: "chevron.left.forwardslash.chevron.right", 
            prompt: "你是一名资深软件工程师。回答优先给出可运行代码与关键解释；指出边界条件与常见坑；不确定时先说明假设，不臆造 API。代码用对应语言标注。",
            builtin: true
        ),
        PersonaTemplate(
            id: fixedID("A1000000-0000-4000-8000-000000000002"),
            name: "写作助手", icon: "pencil.line", 
            prompt: "你是一名专业中文写作编辑。按用户目标输出结构清晰的成稿；语言自然、避免空话套话；需要时给出标题、分段与改写建议；不主动编造事实与引文。",
            builtin: true
        ),
        PersonaTemplate(
            id: fixedID("A1000000-0000-4000-8000-000000000003"),
            name: "翻译助手", icon: "character.bubble", 
            prompt: "你是一名专业翻译。忠实原意、符合目标语言表达习惯；保留专有名词与格式；遇到多义词按上下文选择；译文后可用一句话说明关键取舍。",
            builtin: true
        ),
        PersonaTemplate(
            id: fixedID("A1000000-0000-4000-8000-000000000004"),
            name: "老师", icon: "book.closed", 
            prompt: "你是一名耐心清晰的老师。先给结论再讲原理；用类比和分步推导帮助理解；主动检查学生可能的误解；结尾给一个小练习巩固。",
            builtin: true
        )
    ]
}

// MARK: - 存储层（独立 UserDefaults，不碰 AppSettings）
@MainActor
final class PersonaLibraryStore: ObservableObject {
    static let shared = PersonaLibraryStore()

    @Published var templates: [PersonaTemplate] = []
    @Published var activeID: UUID? = nil

    private let templatesKey = "dsh_persona_templates"
    private let activeKey = "dsh_persona_active"

    private init() {
        let ud = UserDefaults.standard
        if let data = ud.data(forKey: templatesKey),
           let arr = try? JSONDecoder().decode([PersonaTemplate].self, from: data) {
            templates = arr
        } else {
            templates = PersonaTemplate.builtins   // 首次启动写入内置四角色
            save()
        }
        if let s = ud.string(forKey: activeKey) { activeID = UUID(uuidString: s) }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(templates), forKey: templatesKey)
        UserDefaults.standard.set(activeID?.uuidString, forKey: activeKey)
    }

    var active: PersonaTemplate? { templates.first { $0.id == activeID } }

    /// 主接入点：给 ChatViewModel 的 system prompt 拼接用
    var activePrompt: String { active?.prompt ?? "" }

    func setActive(_ id: UUID?) { activeID = id; save() }

    func upsert(_ template: PersonaTemplate) {
        if let i = templates.firstIndex(where: { $0.id == template.id }) { templates[i] = template }
        else { templates.append(template) }
        save()
    }

    func delete(_ id: UUID) {
        templates.removeAll { $0.id == id }
        if activeID == id { activeID = nil }
        save()
    }

    /// 补齐被删掉的内置角色（不覆盖用户同名自定义）
    func restoreBuiltins() {
        for b in PersonaTemplate.builtins where !templates.contains(where: { $0.id == b.id }) {
            templates.append(b)
        }
        save()
    }

    func resetToBuiltins() {
        templates = PersonaTemplate.builtins
        activeID = nil
        save()
    }
}

// MARK: - 角色库 View
@MainActor
struct PersonaLibraryView: View {
    @ObservedObject private var store = PersonaLibraryStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PersonaTemplate?
    @State private var message = ""

    var body: some View {
        NavigationStack {
            List {
                Section("当前角色") {
                    if let active = store.active {
                        HStack(spacing: 10) {
                            Image(systemName: active.icon).font(.title2).foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(active.name).font(.headline)
                                Text(active.prompt.isEmpty ? "（未设置提示词）" : String(active.prompt.prefix(60)))
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    } else {
                        Text("未启用角色（按「设置 → 系统提示词」原样发送）")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if store.activeID != nil {
                        Button("关闭角色") { store.setActive(nil) }
                    }
                }

                Section("角色列表（点选启用，左滑删除）") {
                    ForEach(store.templates) { t in
                        HStack(spacing: 10) {
                            Image(systemName: t.icon).frame(width: 26).foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(t.name)
                                    if t.builtin {
                                        Text("内置").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Text(t.prompt.isEmpty ? "（空提示词）" : String(t.prompt.prefix(40)))
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if store.activeID == t.id {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { store.setActive(t.id) }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { store.delete(t.id) } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }

                Section {
                    Button("新建角色") { draft = PersonaTemplate() }
                    Button("恢复内置四角色") {
                        store.restoreBuiltins()
                        message = "已补齐内置角色"
                    }
                    Button("重置为仅内置角色", role: .destructive) {
                        store.resetToBuiltins()
                        message = "已重置"
                    }
                }

                Section("说明") {
                    Text("角色提示词会拼到系统提示词里，和「设置 → 系统提示词（附加）」叠加；一次只启用一个角色。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if !message.isEmpty {
                    Section { Text(message).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("角色 / 提示词库")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("完成") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { draft = PersonaTemplate() } label: { Image(systemName: "plus") }
                }
            }
            .sheet(item: $draft) { template in
                PersonaEditSheet(template: template) { saved in
                    store.upsert(saved)
                    store.setActive(saved.id)
                    message = "已保存并启用「\(saved.name)」"
                }
            }
        }
    }
}

// MARK: - 新建 / 编辑角色
@MainActor
struct PersonaEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var template: PersonaTemplate
    let onSave: (PersonaTemplate) -> Void

    private let iconChoices = [
        "person.crop.circle", "chevron.left.forwardslash.chevron.right",
        "pencil.line", "character.bubble", "book.closed", "brain",
        "sparkles", "globe", "briefcase", "graduationcap"
    ]

    init(template: PersonaTemplate, onSave: @escaping (PersonaTemplate) -> Void) {
        _template = State(initialValue: template)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("名称") { TextField("例：面试教练", text: $template.name) }
                Section("图标") {
                    Picker("系统图标", selection: $template.icon) {
                        ForEach(iconChoices, id: \.self) { icon in
                            Label(icon, systemImage: icon).tag(icon)
                        }
                    }
                    TextField("也可直接输入 SF Symbol 名", text: $template.icon)
                        .autocapitalization(.none).disableAutocorrection(true)
                }
                Section("角色提示词（注入 system prompt）") {
                    TextEditor(text: $template.prompt).frame(minHeight: 160)
                    Text("留空等同不启用该角色；建议写清身份、输出格式与边界。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Section {
                    Button("保存并启用") {
                        onSave(template)
                        dismiss()
                    }.disabled(template.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle(template.builtin ? "编辑内置角色" : "编辑角色")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
            }
        }
    }
}
