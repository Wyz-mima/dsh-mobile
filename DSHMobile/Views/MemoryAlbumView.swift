import SwiftUI
import Foundation

// MARK: - 主界面：回忆相册

struct MemoryAlbumView: View {
    @StateObject private var core = MemoryAlbumCore.shared

    @State private var composeDraft = MemoryAlbumCore.blankAlbum()
    @State private var isComposing = false
    @State private var composeIsNew = true
    @State private var showingStats = false

    var body: some View {
        NavigationStack {
            List {
                if !core.onThisDay.isEmpty {
                    onThisDaySection
                }
                statsSummarySection
                timelineSection
            }
            .navigationTitle("回忆相册")
            .searchable(text: $core.searchText,
                        prompt: Text("搜索标题 / 地点 / 记录"))
            .toolbar { toolbarContent }
            .sheet(isPresented: $isComposing) { composeSheet }
            .sheet(isPresented: $showingStats) { statsSheet }
        }
        .environmentObject(core)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button {
                showingStats = true
            } label: {
                Image(systemName: "chart.bar.fill")
            }
            .accessibilityLabel("回忆统计")
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Picker("排序方式", selection: $core.sortMode) {
                    ForEach(MemoryAlbumSortMode.allCases) { mode in
                        Label(mode.rawValue, systemImage: mode.symbol).tag(mode)
                    }
                }
                Picker("心情筛选", selection: $core.moodFilter) {
                    Text("全部心情").tag(nil as MemoryAlbumMood?)
                    ForEach(MemoryAlbumMood.allCases) { mood in
                        Label(mood.label, systemImage: mood.symbol)
                            .tag(mood as MemoryAlbumMood?)
                    }
                }
                Button {
                    core.showFavoritesOnly.toggle()
                } label: {
                    Label(core.showFavoritesOnly ? "显示全部" : "只看收藏",
                          systemImage: core.showFavoritesOnly ? "square.grid.2x2" : "star.fill")
                }
                Divider()
                Button {
                    core.resetToSamples()
                } label: {
                    Label("恢复示例数据", systemImage: "arrow.counterclockwise")
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
            }
            .accessibilityLabel("筛选与排序")
        }
        ToolbarItem(placement: .bottomBar) {
            Button { startAdd() } label: {
                Label("新建回忆", systemImage: "plus.circle.fill")
            }
        }
    }

    // MARK: 那年今天

    @ViewBuilder
    private var onThisDaySection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(core.onThisDay) { album in
                        NavigationLink {
                            MemoryAlbumDetailView(albumID: album.id)
                        } label: {
                            onThisDayCard(album)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Label("那年今天 · \(core.onThisDay.count) 段回忆",
                  systemImage: "clock.arrow.circlepath")
        }
    }

    private func onThisDayCard(_ album: MemoryAlbum) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                memoryAlbumColor(fromHex: album.coverHex)
                    .frame(width: 150, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Text(MemoryAlbumCore.displayYear(album.date))
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(Color.black.opacity(0.35),
                                in: RoundedRectangle(cornerRadius: 6))
                    .padding(8)
            }
            Text(album.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(album.location.isEmpty ? "未标记地点" : album.location)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 150, alignment: .leading)
    }

    // MARK: 概览统计

    private var statsSummarySection: some View {
        Section {
            HStack(spacing: 12) {
                statTile(title: "回忆", value: "\(core.albums.count)",
                         symbol: "photo.stack", hex: "#4A90D9")
                statTile(title: "记录", value: "\(core.totalEntries)",
                         symbol: "text.bubble", hex: "#F5A623")
                statTile(title: "收藏", value: "\(core.favoriteCount)",
                         symbol: "star.fill", hex: "#E8708B")
            }
        } header: {
            Label("回忆概览 · \(core.yearSpanDescription)", systemImage: "chart.pie")
        }
    }

    private func statTile(title: String, value: String, symbol: String, hex: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(memoryAlbumColor(fromHex: hex))
            Text(value)
                .font(.title3.bold())
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    // MARK: 时间轴

    @ViewBuilder
    private var timelineSection: some View {
        let groups = core.groupedByYear(core.timeline)
        if groups.isEmpty {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("还没有符合条件的回忆")
                        .font(.headline)
                    Text("点击底部「新建回忆」开始记录，或调整筛选条件。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            }
        } else {
            ForEach(groups, id: \.year) { group in
                Section {
                    ForEach(group.albums) { album in
                        NavigationLink {
                            MemoryAlbumDetailView(albumID: album.id)
                        } label: {
                            albumRow(album)
                        }
                        .contextMenu {
                            Button {
                                startEdit(album)
                            } label: {
                                Label("编辑回忆", systemImage: "pencil")
                            }
                            Button {
                                core.duplicateAlbum(id: album.id)
                            } label: {
                                Label("复制回忆", systemImage: "doc.on.doc")
                            }
                            Button {
                                core.toggleFavorite(id: album.id)
                            } label: {
                                Label(album.isFavorite ? "取消收藏" : "标记收藏",
                                      systemImage: album.isFavorite ? "star.slash" : "star")
                            }
                            Divider()
                            Button(role: .destructive) {
                                core.deleteAlbum(id: album.id)
                            } label: {
                                Label("删除回忆", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("\(group.year) 年")
                            .font(.headline)
                        Spacer()
                        Text("\(group.albums.count) 本")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func albumRow(_ album: MemoryAlbum) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8)
                .fill(memoryAlbumColor(fromHex: album.coverHex))
                .frame(width: 44, height: 44)
                .overlay(
                    Image(systemName: core.mood(of: album).symbol)
                        .foregroundStyle(.white)
                )
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(album.title)
                        .font(.headline)
                        .lineLimit(1)
                    if album.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                    }
                }
                HStack(spacing: 6) {
                    Text(MemoryAlbumCore.displayDate(album.date))
                    Text("·")
                    Text(album.location.isEmpty ? "未标记地点" : album.location)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                if let last = album.entries.last {
                    Text(last.text)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: 新建 / 编辑

    private func startAdd() {
        composeDraft = MemoryAlbumCore.blankAlbum()
        composeIsNew = true
        isComposing = true
    }

    private func startEdit(_ album: MemoryAlbum) {
        composeDraft = album
        composeIsNew = false
        isComposing = true
    }

    @ViewBuilder
    private var composeSheet: some View {
        MemoryAlbumComposeView(draft: $composeDraft, isNew: composeIsNew) { saved in
            if composeIsNew {
                _ = core.addAlbum(saved)
            } else {
                core.updateAlbum(saved)
            }
            isComposing = false
        }
        .environmentObject(core)
    }

    // MARK: 统计详情页

    private var statsSheet: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(core.moodCounts, id: \.mood.id) { item in
                        HStack(spacing: 10) {
                            Label(item.mood.label, systemImage: item.mood.symbol)
                                .foregroundStyle(memoryAlbumColor(fromHex: item.mood.hex))
                            Spacer()
                            Text("\(item.count) 本")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("心情分布")
                }
                Section {
                    LabeledContent("照片描述", value: "\(core.photoDescriptionCount)")
                    LabeledContent("时间跨度", value: core.yearSpanDescription)
                    LabeledContent("收藏相册", value: "\(core.favoriteCount)")
                    LabeledContent("那年今天", value: "\(core.onThisDay.count)")
                } header: {
                    Text("更多统计")
                }
            }
            .navigationTitle("回忆统计")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showingStats = false }
                }
            }
        }
        .environmentObject(core)
    }
}

// MARK: - 回忆详情页

struct MemoryAlbumDetailView: View {
    @EnvironmentObject private var core: MemoryAlbumCore
    let albumID: String

    @State private var newText = ""
    @State private var isPhotoDescription = false
    @State private var editingEntry: MemoryAlbumEntry?
    @State private var editingText = ""

    init(albumID: String) {
        self.albumID = albumID
    }

    private var album: MemoryAlbum? {
        core.albums.first { $0.id == albumID }
    }

    var body: some View {
        Group {
            if let album = album {
                albumContent(album)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "trash")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("这本回忆已被删除")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("回忆详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { detailToolbar }
        .sheet(item: $editingEntry) { entry in
            entryEditSheet(entry)
        }
    }

    @ToolbarContentBuilder
    private var detailToolbar: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Button {
                core.toggleFavorite(id: albumID)
            } label: {
                Image(systemName: (album?.isFavorite ?? false) ? "star.fill" : "star")
                    .foregroundStyle((album?.isFavorite ?? false) ? Color.yellow : Color.secondary)
            }
            .accessibilityLabel("标记收藏")
        }
    }

    @ViewBuilder
    private func albumContent(_ album: MemoryAlbum) -> some View {
        List {
            Section {
                coverHeader(album)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section {
                ForEach(album.entries) { entry in
                    entryRow(entry)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            editingText = entry.text
                            editingEntry = entry
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                core.deleteEntry(albumID: albumID, entryID: entry.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                }
                addEntryRow
            } header: {
                Text("文字记录与照片描述 · \(album.entries.count)")
            }
            Section {
                Button(role: .destructive) {
                    core.deleteAlbum(id: albumID)
                } label: {
                    Label("删除这本回忆", systemImage: "trash")
                }
            }
        }
    }

    private func coverHeader(_ album: MemoryAlbum) -> some View {
        let mood = core.mood(of: album)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: mood.symbol)
                    .font(.title)
                Text(mood.label)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if album.isFavorite {
                    Image(systemName: "star.fill")
                        .foregroundStyle(.yellow)
                }
            }
            .foregroundStyle(.white)
            Text(album.title)
                .font(.title2.bold())
                .foregroundStyle(.white)
            HStack(spacing: 14) {
                Label(MemoryAlbumCore.displayDate(album.date), systemImage: "calendar")
                Label(album.location.isEmpty ? "未标记地点" : album.location,
                      systemImage: "mappin.circle")
            }
            .font(.caption)
            .foregroundStyle(.white.opacity(0.9))
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .bottomLeading)
        .background(
            LinearGradient(
                colors: [memoryAlbumColor(fromHex: album.coverHex).opacity(0.6),
                         memoryAlbumColor(fromHex: album.coverHex)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private func entryRow(_ entry: MemoryAlbumEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: entry.isPhotoDescription ? "photo" : "text.bubble")
                .foregroundStyle(entry.isPhotoDescription ? Color.blue : Color.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.text)
                    .font(.body)
                Text(MemoryAlbumCore.displayDate(entry.createdAt))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var addEntryRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("类型", selection: $isPhotoDescription) {
                Text("文字记录").tag(false)
                Text("照片描述").tag(true)
            }
            .pickerStyle(.segmented)
            TextField(isPhotoDescription ? "描述这张照片里的画面…" : "写下这一刻…",
                      text: $newText, axis: .vertical)
                .lineLimit(3)
            HStack {
                Spacer()
                Button {
                    core.addEntry(to: albumID,
                                  text: newText,
                                  isPhotoDescription: isPhotoDescription)
                    newText = ""
                } label: {
                    Label("添加记录", systemImage: "plus.circle.fill")
                }
                .disabled(newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.vertical, 6)
    }

    private func entryEditSheet(_ entry: MemoryAlbumEntry) -> some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $editingText)
                        .frame(minHeight: 140)
                } header: {
                    Text(entry.isPhotoDescription ? "照片描述" : "记录内容")
                }
            }
            .navigationTitle("编辑记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { editingEntry = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        core.updateEntry(albumID: albumID,
                                         entryID: entry.id,
                                         newText: editingText)
                        editingEntry = nil
                    }
                }
            }
        }
    }
}

// MARK: - 新建 / 编辑表单

struct MemoryAlbumComposeView: View {
    @EnvironmentObject private var core: MemoryAlbumCore
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: MemoryAlbum
    let isNew: Bool
    let onSave: (MemoryAlbum) -> Void

    init(draft: Binding<MemoryAlbum>, isNew: Bool, onSave: @escaping (MemoryAlbum) -> Void) {
        self._draft = draft
        self.isNew = isNew
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("回忆标题", text: $draft.title)
                    DatePicker("发生日期", selection: $draft.date,
                               displayedComponents: .date)
                    TextField("地点（可选）", text: $draft.location)
                } header: {
                    Text("基本信息")
                }
                Section {
                    Picker("心情标签", selection: $draft.mood) {
                        ForEach(MemoryAlbumMood.allCases) { mood in
                            Label(mood.label, systemImage: mood.symbol)
                                .tag(mood.rawValue)
                        }
                    }
                    .pickerStyle(.menu)
                } header: {
                    Text("心情")
                }
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 12) {
                        ForEach(MemoryAlbumCore.coverPalette, id: \.self) { hex in
                            Button {
                                draft.coverHex = hex
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(memoryAlbumColor(fromHex: hex))
                                    if draft.coverHex == hex {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(width: 40, height: 40)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("封面颜色 \(hex)")
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("封面颜色")
                }
                Section {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(memoryAlbumColor(fromHex: draft.coverHex))
                            .frame(width: 54, height: 54)
                            .overlay(
                                Image(systemName: selectedMood.symbol)
                                    .foregroundStyle(.white)
                            )
                        VStack(alignment: .leading, spacing: 4) {
                            Text(draft.title.isEmpty ? "未命名回忆" : draft.title)
                                .font(.headline)
                            Text(MemoryAlbumCore.displayDate(draft.date))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(selectedMood.label)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("封面预览")
                } footer: {
                    Text("保存后将存入本地，当前共 \(core.albums.count) 本回忆。")
                }
            }
            .navigationTitle(isNew ? "新建回忆" : "编辑回忆")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { onSave(draft) }
                }
            }
        }
    }

    private var selectedMood: MemoryAlbumMood {
        MemoryAlbumMood(rawValue: draft.mood) ?? .joyful
    }
}
