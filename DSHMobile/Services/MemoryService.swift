import Foundation

// 长期记忆：用户可让 App 记住的事实，持久化后在每次对话注入 system prompt
final class MemoryService: ObservableObject {
    static let shared = MemoryService()
    @Published var items: [String] = []
    private let key = "dsh_memories"

    private init() { load() }

    func load() {
        guard let arr = UserDefaults.standard.stringArray(forKey: key), !arr.isEmpty else {
            items = []
            return
        }
        items = arr
    }
    func save() { UserDefaults.standard.set(items, forKey: key) }
    func add(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !items.contains(t) else { return }
        items.append(t); save()
    }
    func remove(at offsets: IndexSet) { items.remove(atOffsets: offsets); save() }
    func remove(_ text: String) { items.removeAll { $0 == text }; save() }
    func clear() { items.removeAll(); save() }

    // 拼进 system prompt 的记忆块
    func promptBlock() -> String {
        guard !items.isEmpty else { return "" }
        return "\n【长期记忆 · 请记住并遵守】\n" + items.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }
}
