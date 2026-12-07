import SwiftUI

// MARK: - 新功能聚合中心
// 把本轮新增的独立功能集中到一个入口，避免分散改动主界面。
struct FeaturesHubView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showQuickPhrases = false
    @State private var showPersonas = false
    @State private var showProfile = false
    @State private var showSnippets = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("本轮新增能力，全部本地存储、可随时修改。")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("个性化") {
                    hubRow(icon: "text.bubble", color: .teal, title: "快捷短语栏",
                           desc: "常用提示词一键填入输入框，可自定义") {
                        showQuickPhrases = true
                    }
                    hubRow(icon: "person.crop.circle.badge.checkmark", color: .indigo, title: "角色提示词库",
                           desc: "内置代码/写作/翻译/老师角色，一键切换") {
                        showPersonas = true
                    }
                    hubRow(icon: "person.text.rectangle", color: .orange, title: "用户画像",
                           desc: "记住称呼/职业/偏好，自动注入每次对话") {
                        showProfile = true
                    }
                }

                Section("编程助手") {
                    hubRow(icon: "code", color: .blue, title: "代码片段库",
                           desc: "收藏常用代码，搜索与快速插入") {
                        showSnippets = true
                    }
                }
            }
            .navigationTitle("新功能")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showQuickPhrases) { QuickPhraseManagerView() }
            .sheet(isPresented: $showPersonas) { PersonaLibraryView() }
            .sheet(isPresented: $showProfile) { UserProfileView() }
            .sheet(isPresented: $showSnippets) {
                CodeSnippetLibraryView { _ in
                    // 片段库在此中心仅作浏览/编辑；填入输入框的快捷路径在主界面快捷栏提供。
                }
            }
        }
    }

    @ViewBuilder
    private func hubRow(icon: String, color: Color, title: String, desc: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3).foregroundStyle(color)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(desc).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
