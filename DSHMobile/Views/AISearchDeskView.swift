import SwiftUI
import Foundation
import UIKit

/// 结果类型过滤范围。
enum AISearchDeskResultKind: String, CaseIterable, Identifiable {
    case all = "全部"
    case online = "在线"
    case offline = "离线"

    var id: String { return rawValue }

    var icon: String {
        switch self {
        case .all: return "tray.full"
        case .online: return "globe"
        case .offline: return "wifi.slash"
        }
    }
}

/// AI 联网搜索工作台：输入问题 -> 匿名 API 联网生成搜索式回答 -> 本地历史/收藏/标签/全文过滤。
/// 纯 SwiftUI + Foundation + UIKit，无第三方依赖，可无参构造。
struct AISearchDeskView: View {

    @StateObject private var core = AISearchDeskCore.shared

    @State private var newTag: String = ""
    @State private var resultKind: AISearchDeskResultKind = .all
    @State private var showTagManager = false
    @State private var showClearConfirm = false
    @State private var showHistoryClearConfirm = false
    @State private var toastText: String = ""
    @State private var showToast = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerCard
                    inputCard
                    optionsCard
                    searchButtons
                    if let result = core.lastResult {
                        resultCard(result)
                    } else {
                        emptyResultCard
                    }
                    filterCard
                    statsRow
                    historySection
                }
                .padding(16)
            }
            .background(backgroundGradient.ignoresSafeArea())
            .navigationTitle("AI 联网搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showTagManager = true
                    } label: {
                        Image(systemName: "tag")
                    }
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showClearConfirm = true
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
            .sheet(isPresented: $showTagManager) { tagManagerSheet }
            .alert("清空全部历史", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) { core.clearAll(); presentToast("历史已清空") }
            } message: {
                Text("将删除全部问答记录，此操作不可撤销。标签目录会保留。")
            }
            .alert("清空提问历史", isPresented: $showHistoryClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) { core.clearSearchHistory(); presentToast("提问历史已清空") }
            } message: {
                Text("仅清空最近提问关键词，不影响问答记录。")
            }
            .overlay { toastOverlay }
        }
    }

    // MARK: - 顶部

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.title2)
                Text("AI 联网搜索工作台")
                    .font(.title3.bold())
            }
            .foregroundStyle(.white)
            Text("输入问题，生成搜索式回答；断网自动降级为本地历史检索。")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.88))
            HStack(spacing: 12) {
                Label("匿名接口", systemImage: "hand.raised")
                Label("本地持久化", systemImage: "internaldrive")
            }
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(
            LinearGradient(colors: [.blue, .purple],
                           startPoint: .topLeading,
                           endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    // MARK: - 输入

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("你的问题", systemImage: "questionmark.bubble")
                    .font(.headline)
                Spacer()
                Button {
                    core.question = ""
                } label: {
                    Label("清空", systemImage: "xmark.circle")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button {
                    pasteQuestion()
                } label: {
                    Label("粘贴", systemImage: "doc.on.clipboard")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            TextEditor(text: $core.question)
                .frame(minHeight: 88)
                .padding(8)
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.gray.opacity(0.25), lineWidth: 1)
                )
            HStack {
                Text("字数：\(core.question.count)")
                Spacer()
                if !core.searchHistory.isEmpty {
                    Button { showHistoryClearConfirm = true } label: {
                        Text("清除提问历史").font(.caption)
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if !core.searchHistory.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(core.searchHistory, id: \.self) { query in
                            Button {
                                core.question = query
                            } label: {
                                Text(query)
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    // MARK: - 选项

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("搜索选项", systemImage: "slider.horizontal.3")
                .font(.headline)
            Toggle(isOn: $core.requireWeb) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("要求联网搜索")
                    Text("在提示词中要求结合最新联网信息")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: $core.requireCitations) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("要求引用来源")
                    Text("要求回答给出参考链接或来源说明")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack {
                Label("本次回答标签", systemImage: "tag")
                    .font(.subheadline)
                Spacer()
                Button { showTagManager = true } label: {
                    Text("管理").font(.caption)
                }
            }
            if core.allTags.isEmpty {
                Text("暂无标签，点“管理”新增")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(core.allTags, id: \.self) { tag in
                            Button {
                                core.toggleActiveTag(tag)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: core.activeTags.contains(tag) ? "checkmark.circle.fill" : "circle")
                                    Text(tag)
                                }
                                .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .tint(core.activeTags.contains(tag) ? .blue : .gray)
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    // MARK: - 操作按钮

    private var searchButtons: some View {
        VStack(spacing: 8) {
            Button {
                Task { await core.performSearch() }
            } label: {
                HStack(spacing: 8) {
                    if core.isSearching { ProgressView().tint(.white) }
                    Image(systemName: "magnifyingglass")
                    Text(core.isSearching ? "正在联网搜索..." : "联网搜索并回答")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
            .disabled(core.isSearching)

            Button {
                core.performOfflineSearch()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "wifi.slash")
                    Text("仅本地检索（离线）").font(.subheadline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .buttonStyle(.bordered)
            .tint(.gray)

            if let error = core.errorMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(error)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(.orange)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    // MARK: - 结果卡片

    private func resultCard(_ record: AISearchDeskRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("最新回答", systemImage: "bubble.right")
                    .font(.headline)
                Spacer()
                if record.isOffline {
                    Label("离线", systemImage: "wifi.slash")
                        .font(.caption2).foregroundStyle(.orange)
                } else {
                    Label("在线", systemImage: "globe")
                        .font(.caption2).foregroundStyle(.green)
                }
            }
            Text(record.question)
                .font(.subheadline.bold())
                .foregroundStyle(.blue)
            Text(record.answer)
                .font(.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if record.hasSources {
                VStack(alignment: .leading, spacing: 4) {
                    Label("引用来源", systemImage: "link")
                        .font(.caption.bold())
                    ForEach(record.sources, id: \.self) { source in
                        Text(source)
                            .font(.caption2)
                            .foregroundStyle(.blue)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            if !record.tags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(record.tags, id: \.self) { tag in
                        Text(tag).font(.caption2)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.blue.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }
            }
            HStack(spacing: 10) {
                Button {
                    copyToPasteboard(record.answer)
                    presentToast("回答已复制")
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button {
                    core.toggleFavorite(id: record.id)
                    presentToast(record.isFavorite ? "已取消收藏" : "已收藏")
                } label: {
                    Label(record.isFavorite ? "已收藏" : "收藏",
                          systemImage: record.isFavorite ? "star.fill" : "star")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .tint(record.isFavorite ? .yellow : .gray)
                .controlSize(.small)
                Spacer()
                Text(formatTime(record.createdAt))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private var emptyResultCard: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles.rectanglestack")
                .font(.system(size: 38))
                .foregroundStyle(.blue.opacity(0.6))
            Text("还没有搜索结果")
                .font(.headline)
            Text("输入一个问题，点“联网搜索并回答”开始")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(30)
        .background(cardBackground)
    }

    // MARK: - 过滤

    private var filterCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("筛选与检索", systemImage: "line.3.horizontal.decrease.circle")
                .font(.headline)
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("关键词全文过滤（问题/回答/标签/来源）", text: $core.keywordFilter)
                    .textFieldStyle(.roundedBorder)
                if !core.keywordFilter.isEmpty {
                    Button { core.keywordFilter = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            Picker("结果类型", selection: $resultKind) {
                ForEach(AISearchDeskResultKind.allCases) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            HStack(spacing: 8) {
                Toggle(isOn: $core.showFavoritesOnly) {
                    Label("仅收藏", systemImage: "star")
                        .font(.subheadline)
                }
                .toggleStyle(.switch)
                Menu {
                    Button {
                        core.selectedTag = AISearchDeskConfig.allTagFilter
                    } label: {
                        Label("全部标签", systemImage: "square.grid.2x2")
                    }
                    ForEach(core.allTags, id: \.self) { tag in
                        Button {
                            core.selectedTag = tag
                        } label: {
                            HStack {
                                Text(tag)
                                if core.selectedTag == tag {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "tag")
                        Text(core.selectedTag).lineLimit(1)
                        Image(systemName: "chevron.down")
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            Text("当前显示 \(visibleRecords.count) / \(core.totalCount) 条")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(cardBackground)
    }

    // MARK: - 统计

    private var statsRow: some View {
        HStack(spacing: 10) {
            statTile(title: "总记录", value: core.totalCount, color: .blue, icon: "tray.full")
            statTile(title: "收藏", value: core.favoriteCount, color: .yellow, icon: "star.fill")
            statTile(title: "离线", value: core.offlineCount, color: .orange, icon: "wifi.slash")
            statTile(title: "标签", value: core.allTags.count, color: .purple, icon: "tag")
        }
    }

    private func statTile(title: String, value: Int, color: Color, icon: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(color)
            Text("\(value)").font(.headline)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(cardBackground)
    }

    // MARK: - 历史列表

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("搜索历史", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                Spacer()
                Text("\(visibleRecords.count) 条")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if visibleRecords.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.title2).foregroundStyle(.secondary)
                    Text("没有符合条件的记录")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(cardBackground)
            } else {
                ForEach(visibleRecords) { record in
                    historyRow(record)
                }
            }
        }
    }

    private func historyRow(_ record: AISearchDeskRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: record.isOffline ? "wifi.slash" : "globe")
                    .foregroundStyle(record.isOffline ? .orange : .green)
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.question)
                        .font(.subheadline.bold())
                        .lineLimit(2)
                    Text(record.answerPreview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        ForEach(record.tags, id: \.self) { tag in
                            Text(tag).font(.caption2)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.purple.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }
                }
                Spacer()
                Button { core.toggleFavorite(id: record.id) } label: {
                    Image(systemName: record.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(record.isFavorite ? .yellow : .gray)
                }
                .buttonStyle(.plain)
            }
            HStack {
                Button {
                    core.applyRecord(id: record.id)
                    presentToast("已载入问题")
                } label: {
                    Label("载入", systemImage: "arrow.up.circle")
                        .font(.caption2)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                Spacer()
                Text(formatTime(record.createdAt))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(cardBackground)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                core.deleteRecord(id: record.id)
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                core.toggleFavorite(id: record.id)
            } label: {
                Label("收藏", systemImage: "star")
            }
            .tint(.yellow)
        }
    }

    // MARK: - 标签管理

    private var tagManagerSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    TextField("新标签名称", text: $newTag)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        core.addTagToCatalog(newTag)
                        newTag = ""
                    } label: {
                        Label("添加", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Text("选中标签会打给下一条回答；点目录标签可切换，左滑删除。")
                    .font(.caption).foregroundStyle(.secondary)
                List {
                    ForEach(core.tagCatalog, id: \.self) { tag in
                        HStack {
                            Button {
                                core.toggleActiveTag(tag)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: core.activeTags.contains(tag) ? "checkmark.circle.fill" : "circle")
                                    Text(tag)
                                    Spacer()
                                    Text("\(core.count(forTag: tag)) 条")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                core.removeTagFromCatalog(tag)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
            .padding(16)
            .navigationTitle("标签管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showTagManager = false }
                }
            }
        }
    }

    // MARK: - 提示与工具

    private var toastOverlay: some View {
        VStack {
            Spacer()
            if showToast {
                Text(toastText)
                    .font(.subheadline)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.bottom, 24)
            }
        }
        .animation(.easeInOut, value: showToast)
        .allowsHitTesting(false)
    }

    private var cardBackground: some View {
        Color(.secondarySystemBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var backgroundGradient: some View {
        LinearGradient(colors: [Color(.systemGroupedBackground), Color(.systemBackground)],
                       startPoint: .top, endPoint: .bottom)
    }

    private var visibleRecords: [AISearchDeskRecord] {
        var list = core.filteredRecords
        switch resultKind {
        case .all: break
        case .online: list = list.filter { !$0.isOffline }
        case .offline: list = list.filter { $0.isOffline }
        }
        return list
    }

    private func presentToast(_ text: String) {
        toastText = text
        showToast = true
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            showToast = false
        }
    }

    private func pasteQuestion() {
        if let text = UIPasteboard.general.string {
            core.question = text
            presentToast("已粘贴")
        } else {
            presentToast("剪贴板为空")
        }
    }

    private func copyToPasteboard(_ text: String) {
        UIPasteboard.general.string = text
    }

    private func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
