import Foundation
import SwiftUI

// MARK: - 快捷短语（Codable，老数据升级不丢）
struct QuickPhrase: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String       // 胶囊上显示的短标签
    var text: String        // 点击后填入输入框的完整内容
    var icon: String        // SF Symbol 名

    init(id: UUID = UUID(), title: String = "新短语", icon: String = "text.bubble", text: String = "") {
        self.id = id
        self.title = title.isEmpty ? "新短语" : title
        self.text = text
        self.icon = icon.isEmpty ? "text.bubble" : icon
    }

    enum CodingKeys: String, CodingKey { case id, title, text, icon }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        title = (try? c.decode(String.self, forKey: .title)) ?? "新短语"
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        icon = (try? c.decode(String.self, forKey: .icon)) ?? "text.bubble"
    }

    private static func fixedID(_ s: String) -> UUID { UUID(uuidString: s) ?? UUID() }

    static let builtins: [QuickPhrase] = [
        QuickPhrase(id: fixedID("B1000000-0000-4000-8000-000000000001"), title: "解释代码", icon: "chevron.left.forwardslash.chevron.right",
                    text: "请逐段解释下面这段代码，指出关键逻辑和可能的边界问题：\n"),
        QuickPhrase(id: fixedID("B1000000-0000-4000-8000-000000000002"), title: "更简洁", icon: "arrow.down.left",
                    text: "请把上面的内容改得更简洁，保留全部关键信息。"),
        QuickPhrase(id: fixedID("B1000000-0000-4000-8000-000000000003"), title: "翻译成中文", icon: "character.bubble",
                    text: "请把下面的内容翻译成中文，保留专有名词和格式：\n"),
        QuickPhrase(id: fixedID("B1000000-0000-4000-8000-000000000004"), title: "给三个方案", icon: "square.on.square",
                    text: "请针对下面的问题给出 3 个可行方案，并对比优缺点，最后给出推荐：\n"),
        QuickPhrase(id: fixedID("B1000000-0000-4000-8000-000000000005"), title: "写测试用例", icon: "checkmark.shield",
                    text: "请为下面这段代码写测试用例，覆盖正常、边界和异常情况：\n"),
        QuickPhrase(id: fixedID("B1000000-0000-4000-8000-000000000006"), title: "总结要点", icon: "list.bullet",
                    text: "请把上面的内容总结成 5 条以内的要点：")
    ]
}

// MARK: - 存储层（独立 UserDefaults，不碰 AppSettings）
@MainActor
final class QuickPhraseStore: ObservableObject {
    static let shared = QuickPhraseStore()

    @Published var phrases: [QuickPhrase] = []
    @Published var enabled: Bool = true

    private let phrasesKey = "dsh_quick_phrases"
    private let enabledKey = "dsh_quick_phrases_enabled"

    private init() {
        let ud = UserDefaults.standard
        if let data = ud.data(forKey: phrasesKey),
           let arr = try? JSONDecoder().decode([QuickPhrase].self, from: data) {
            phrases = arr
        } else {
            phrases = QuickPhrase.builtins   // 首次启动写入内置短语
            save()
        }
        if ud.object(forKey: enabledKey) != nil { enabled = ud.bool(forKey: enabledKey) }
    }

    private func save() {
        let ud = UserDefaults.standard
        ud.set(try? JSONEncoder().encode(phrases), forKey: phrasesKey)
        ud.set(enabled, forKey: enabledKey)
    }

    func setEnabled(_ on: Bool) { enabled = on; save() }

    func upsert(_ phrase: QuickPhrase) {
        if let i = phrases.firstIndex(where: { $0.id == phrase.id }) { phrases[i] = phrase }
        else { phrases.append(phrase) }
        save()
    }

    func delete(_ id: UUID) { phrases.removeAll { $0.id == id }; save() }

    /// 补齐被删掉的内置短语，不覆盖用户已有内容
    func restoreBuiltins() {
        for p in QuickPhrase.builtins where !phrases.contains(where: { $0.id == p.id }) {
            phrases.append(p)
        }
        save()
    }

    func resetToBuiltins() { phrases = QuickPhrase.builtins; save() }
}

// MARK: - 底部快捷栏（接入输入区用）
@MainActor
struct QuickPhraseBar: View {
    @ObservedObject private var store = QuickPhraseStore.shared
    let onTap: (String) -> Void

    var body: some View {
        if store.enabled && !store.phrases.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.phrases) { phrase in
                        Button { onTap(phrase.text) } label: {
                            HStack(spacing: 4) {
                                Image(systemName: phrase.icon).font(.caption2)
                                Text(phrase.title).font(.caption)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(.white.opacity(0.15)))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 34)
        }
    }
}

// MARK: - 管理界面
@MainActor
struct QuickPhraseManagerView: View {
    @ObservedObject private var store = QuickPhraseStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var draft: QuickPhrase?
    @State private var message = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("显示快捷短语栏", isOn: Binding(
                        get: { store.enabled },
                        set: { store.setEnabled($0) }))
                    Text("点击短语会把完整内容填入输入框，不会自动发送。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Section("短语列表（左滑删除）") {
                    ForEach(store.phrases) { phrase in
                        HStack(spacing: 10) {
                            Image(systemName: phrase.icon).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(phrase.title)
                                Text(phrase.text.isEmpty ? "（空内容）" : String(phrase.text.prefix(50)))
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { draft = phrase }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { store.delete(phrase.id) } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
                Section {
                    Button("新建短语") { draft = QuickPhrase() }
                    Button("恢复内置短语") { store.restoreBuiltins(); message = "已补齐内置短语" }
                    Button("重置为仅内置短语", role: .destructive) { store.resetToBuiltins(); message = "已重置" }
                }
                if !message.isEmpty {
                    Section { Text(message).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("快捷短语")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("完成") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { draft = QuickPhrase() } label: { Image(systemName: "plus") }
                }
            }
            .sheet(item: $draft) { phrase in
                QuickPhraseEditSheet(phrase: phrase) { saved in
                    store.upsert(saved)
                    message = "已保存「\(saved.title)」"
                }
            }
        }
    }
}

// MARK: - 新建 / 编辑短语
@MainActor
struct QuickPhraseEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var phrase: QuickPhrase
    let onSave: (QuickPhrase) -> Void

    private let iconChoices = [
        "text.bubble", "chevron.left.forwardslash.chevron.right", "arrow.down.left",
        "character.bubble", "square.on.square", "checkmark.shield", "list.bullet", "sparkles"
    ]

    init(phrase: QuickPhrase, onSave: @escaping (QuickPhrase) -> Void) {
        _phrase = State(initialValue: phrase)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("标签（胶囊上显示的短文字）") {
                    TextField("例：解释代码", text: $phrase.title)
                }
                Section("填入输入框的内容") {
                    TextEditor(text: $phrase.text).frame(minHeight: 140)
                }
                Section("图标") {
                    Picker("系统图标", selection: $phrase.icon) {
                        ForEach(iconChoices, id: \.self) { icon in
                            Label(icon, systemImage: icon).tag(icon)
                        }
                    }
                }
                Section {
                    Button("保存") {
                        onSave(phrase)
                        dismiss()
                    }.disabled(phrase.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("编辑短语")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
            }
        }
    }
}
