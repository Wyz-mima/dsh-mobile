import SwiftUI

/// AI 工具市场主视图：工具目录 + AI 智能匹配 + 调用模拟 + 历史
struct ToolBazaarLabView: View {
    @StateObject private var core = ToolBazaarLabCore()
    @State private var query = ""
    @State private var selectedCategory = "全部"
    @State private var activeTool: ToolBazaarLabTool?
    @State private var inputText = ""

    private let categories = ["全部", "信息", "创作", "效率", "开发"]

    var body: some View {
        NavigationStack {
            TabView {
                marketplace
                    .tabItem { Label("工具市场", systemImage: "square.grid.2x2") }
                historyPanel
                    .tabItem { Label("调用历史", systemImage: "clock.arrow.circlepath") }
            }
            .navigationTitle("Tool Bazaar Lab")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - 工具市场
    private var marketplace: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                searchCard
                if !core.recommendationReason.isEmpty {
                    recommendationCard
                }
                if let tool = activeTool {
                    invokeCard(tool)
                }
                categoryBar
                toolGrid
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
    }

    /// 需求输入 + AI 推荐按钮
    private var searchCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.purple)
                Text("描述你的需求，AI 帮你挑工具")
                    .font(.subheadline.weight(.semibold))
            }
            TextField("例如：帮我把这段中文翻译成英文并总结", text: $query, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
            HStack {
                Button {
                    Task { await core.matchTools(for: query) }
                } label: {
                    HStack(spacing: 6) {
                        if core.isMatching {
                            ProgressView().frame(width: 14, height: 14)
                        }
                        Text(core.isMatching ? "匹配中…" : "AI 推荐工具")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .disabled(core.isMatching || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if !core.recommendationReason.isEmpty {
                    Button("清除") { core.clearRecommendation() }
                        .buttonStyle(.bordered)
                }
            }
            Text(core.lastNotice)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    /// AI / 本地推荐结果卡片
    private var recommendationCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("AI 推荐理由", systemImage: "wand.and.stars")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.purple)
            Text(core.recommendationReason)
                .font(.footnote)
            Text("已高亮 \(core.recommendedIDs.count) 个推荐工具")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.purple.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    }

    /// 当前工具的调用面板
    private func invokeCard(_ tool: ToolBazaarLabTool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("调用 · \(tool.name)", systemImage: tool.symbol)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("收起") { activeTool = nil }
                    .font(.caption)
            }
            TextField(tool.parameterHint, text: $inputText, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
            Button {
                guard !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                let current = tool
                let text = inputText
                Task { await core.invoke(current, input: text) }
            } label: {
                HStack {
                    if core.busyToolID == tool.id {
                        ProgressView().frame(width: 14, height: 14)
                    }
                    Text(core.busyToolID == tool.id ? "调用中…" : "执行工具")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(tool.isAIPowered ? Color.purple : Color.green)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .disabled(core.busyToolID != nil)

            if let latest = core.records.first, latest.toolID == tool.id {
                VStack(alignment: .leading, spacing: 4) {
                    Text("输出 · \(originLabel(latest.origin))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(latest.output)
                        .font(.footnote)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    /// 分类筛选
    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        Text(category)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(selectedCategory == category ? Color.blue : Color(.tertiarySystemFill))
                            .foregroundStyle(selectedCategory == category ? .white : .primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// 工具卡片列表
    private var toolGrid: some View {
        LazyVStack(spacing: 12) {
            ForEach(filteredTools) { tool in
                toolCard(tool)
            }
        }
    }

    private func toolCard(_ tool: ToolBazaarLabTool) -> some View {
        let recommended = core.recommendedIDs.contains(tool.id)
        let favorited = core.favorites.contains(tool.id)
        return HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: recommended ? [.purple, .blue] : [.blue, .cyan],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: tool.symbol)
                    .font(.title3)
                    .foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(tool.name)
                        .font(.subheadline.weight(.semibold))
                    if recommended {
                        Text("AI 推荐")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.purple.opacity(0.18))
                            .foregroundStyle(.purple)
                            .clipShape(Capsule())
                    }
                }
                Text(tool.toolDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text(tool.category)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(.tertiarySystemFill))
                        .clipShape(Capsule())
                    Text(tool.isAIPowered ? "AI 驱动" : "本地模拟")
                        .font(.caption2)
                        .foregroundStyle(tool.isAIPowered ? .purple : .green)
                }
            }

            Spacer(minLength: 4)

            VStack(spacing: 8) {
                Button {
                    core.toggleFavorite(tool.id)
                } label: {
                    Image(systemName: favorited ? "star.fill" : "star")
                        .foregroundStyle(favorited ? .yellow : .secondary)
                }
                .buttonStyle(.plain)
                Button {
                    activeTool = tool
                    inputText = ""
                } label: {
                    Text("调用")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.blue.opacity(0.15))
                        .foregroundStyle(.blue)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            if recommended {
                RoundedRectangle(cornerRadius: 14).stroke(Color.purple.opacity(0.6), lineWidth: 1.5)
            }
        }
    }

    // MARK: - 调用历史
    private var historyPanel: some View {
        List {
            if core.records.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("还没有调用记录")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            } else {
                ForEach(core.records) { record in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(record.toolName)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(originLabel(record.origin))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(record.origin == "fallback" ? .orange : .green)
                        }
                        Text("输入：\(record.input)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Text(record.output)
                            .font(.footnote)
                            .lineLimit(4)
                        Text(record.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { indexSet in
                    core.deleteRecords(at: indexSet)
                }
                Section {
                    Button("清空全部历史", role: .destructive) { core.clearRecords() }
                }
            }
        }
    }

    // MARK: - 辅助
    private var filteredTools: [ToolBazaarLabTool] {
        if selectedCategory == "全部" { return core.tools }
        return core.tools.filter { $0.category == selectedCategory }
    }

    private func originLabel(_ origin: String) -> String {
        origin == "ai" ? "AI 生成" : (origin == "fallback" ? "离线降级" : "本地模拟")
    }
}
