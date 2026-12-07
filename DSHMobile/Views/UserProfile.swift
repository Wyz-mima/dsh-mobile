import Foundation
import SwiftUI

// MARK: - 用户画像（Codable，老数据升级不丢）
struct UserProfile: Codable, Hashable {
    var nickname: String       // 希望 AI 怎么称呼你
    var occupation: String     // 职业 / 身份
    var preferredTone: String  // 期望的回答风格
    var goals: String          // 当前关注点 / 目标
    var extraNotes: String     // 其他偏好，如"用中文""先给结论"

    init(nickname: String = "", occupation: String = "", preferredTone: String = "",
         goals: String = "", extraNotes: String = "") {
        self.nickname = nickname
        self.occupation = occupation
        self.preferredTone = preferredTone
        self.goals = goals
        self.extraNotes = extraNotes
    }

    enum CodingKeys: String, CodingKey {
        case nickname, occupation, preferredTone, goals, extraNotes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nickname = (try? c.decode(String.self, forKey: .nickname)) ?? ""
        occupation = (try? c.decode(String.self, forKey: .occupation)) ?? ""
        preferredTone = (try? c.decode(String.self, forKey: .preferredTone)) ?? ""
        goals = (try? c.decode(String.self, forKey: .goals)) ?? ""
        extraNotes = (try? c.decode(String.self, forKey: .extraNotes)) ?? ""
    }

    var isEmpty: Bool {
        [nickname, occupation, preferredTone, goals, extraNotes]
            .allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

// MARK: - 存储层（独立 UserDefaults，不碰 AppSettings / 长期记忆）
@MainActor
final class UserProfileStore: ObservableObject {
    static let shared = UserProfileStore()

    @Published var profile: UserProfile = UserProfile()
    @Published var enabled: Bool = true

    private let profileKey = "dsh_user_profile"
    private let enabledKey = "dsh_user_profile_enabled"

    private init() {
        let ud = UserDefaults.standard
        if let data = ud.data(forKey: profileKey),
           let p = try? JSONDecoder().decode(UserProfile.self, from: data) {
            profile = p
        }
        if ud.object(forKey: enabledKey) != nil { enabled = ud.bool(forKey: enabledKey) }
    }

    func save() {
        let ud = UserDefaults.standard
        ud.set(try? JSONEncoder().encode(profile), forKey: profileKey)
        ud.set(enabled, forKey: enabledKey)
    }

    func setEnabled(_ on: Bool) { enabled = on; save() }

    func reset() { profile = UserProfile(); save() }

    /// 主接入点：拼进 system prompt 的文本块；未启用或全空则返回 ""
    var promptBlock: String {
        guard enabled, !profile.isEmpty else { return "" }
        var lines: [String] = []
        let n = profile.nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let o = profile.occupation.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = profile.preferredTone.trimmingCharacters(in: .whitespacesAndNewlines)
        let g = profile.goals.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = profile.extraNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { lines.append("称呼用户：\(n)") }
        if !o.isEmpty { lines.append("用户身份：\(o)") }
        if !t.isEmpty { lines.append("回答风格：\(t)") }
        if !g.isEmpty { lines.append("关注目标：\(g)") }
        if !e.isEmpty { lines.append("其他偏好：\(e)") }
        guard !lines.isEmpty else { return "" }
        return "\n【用户画像 · 请据此调整称呼与风格】\n" + lines.joined(separator: "\n")
    }
}

// MARK: - 用户画像编辑 View
@MainActor
struct UserProfileView: View {
    @ObservedObject private var store = UserProfileStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("注入用户画像到系统提示词", isOn: Binding(
                        get: { store.enabled },
                        set: { store.setEnabled($0) }))
                    Text("填好后每次对话自动带上， AI 会按你的称呼和偏好回答。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Section("基本信息") {
                    TextField("希望 AI 怎么称呼你，例：小陈", text: $store.profile.nickname)
                    TextField("职业 / 身份，例：iOS 工程师", text: $store.profile.occupation)
                }
                Section("回答偏好") {
                    TextField("风格，例：简洁、先给结论再解释", text: $store.profile.preferredTone)
                    TextField("当前目标，例：正在学 Swift 并发", text: $store.profile.goals)
                    TextField("其他偏好，例：全程中文、给可运行代码", text: $store.profile.extraNotes, axis: .vertical)
                        .lineLimit(2...4)
                }
                Section("将注入的内容（预览）") {
                    Text(store.promptBlock.isEmpty ? "（未填写或未启用）" : store.promptBlock)
                        .font(.caption2).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Section {
                    Button("保存") { store.save(); dismiss() }
                    Button("清空画像", role: .destructive) { store.reset() }
                }
            }
            .navigationTitle("用户画像")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { store.save(); dismiss() }
                }
            }
        }
    }
}
