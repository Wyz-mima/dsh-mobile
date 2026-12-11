import SwiftUI
// MARK: - 主视图：世界观项目列表（CRUD 入口）
struct WorldBuilderView: View {
    @StateObject private var store = WorldBuilderStore()
    @State private var showingProjectEditor = false
    @State private var editingProject: WorldBuilderProject? = nil
    @State private var showingIO = false
    var body: some View {
        NavigationStack {
            List {
                Section("世界观项目") {
                    ForEach(store.projects) { project in
                        NavigationLink {
                            WorldBuilderProjectDetailView(store: store, projectID: project.id)
                        } label: { WorldBuilderProjectRow(project: project, count: project.entries.count) }
                    }
                    .onDelete { idx in for i in idx { store.deleteProject(store.projects[i].id) } }
                    Button { editingProject = nil; showingProjectEditor = true } label: { Label("新建世界观", systemImage: "plus.circle.fill") }
                }
                Section("内置示例") {
                    Button {
                        store.projects = [WorldBuilderSamples.project]; store.save()
                        store.status = "已恢复示例世界观「星陨纪元」"
                    } label: { Label("载入示例世界观", systemImage: "arrow.clockwise") }
                }
            }
            .navigationTitle("WorldBuilder")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingIO = true } label: { Label("导入导出", systemImage: "square.and.arrow.on.square") }
                }
            }
            .sheet(isPresented: $showingProjectEditor) { WorldBuilderProjectEditorView(store: store, project: editingProject) }
            .sheet(isPresented: $showingIO) { WorldBuilderIOView(store: store) }
        }
    }
}
struct WorldBuilderProjectRow: View {
    let project: WorldBuilderProject
    let count: Int
    var body: some View {
        HStack(spacing: 12) {
            Text(project.coverEmoji).font(.largeTitle)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(project.title).font(.headline)
                    Text(project.genre.rawValue).font(.caption).foregroundStyle(.secondary)
                }
                Text(project.summary.isEmpty ? "暂无简介" : project.summary)
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                Text("\(count) 个设定条目").font(.caption2).foregroundStyle(.tertiary)
            }
        }.padding(.vertical, 4)
    }
}
// MARK: - 项目详情：分类筛选 / 设定列表 / 时间线切换
struct WorldBuilderProjectDetailView: View {
    @ObservedObject var store: WorldBuilderStore
    let projectID: UUID
    @State private var mode = 0
    @State private var selectedCategory: WorldBuilderCategory? = nil
    @State private var showingEntryEditor = false
    @State private var editingEntry: WorldBuilderEntry? = nil
    @State private var showingAI = false
    @State private var showingProjectEdit = false
    private var project: WorldBuilderProject? { store.project(byID: projectID) }
    private var tagOptions: [String] { WorldBuilderRelations.allTags(in: project?.entries ?? []) }
    private func filtered(_ p: WorldBuilderProject) -> [WorldBuilderEntry] {
        WorldBuilderRelations.filter(p.entries, query: store.query, tag: store.tagFilter, category: selectedCategory)
    }
    private func categoryChip(_ c: WorldBuilderCategory?, _ title: String) -> some View {
        Button { selectedCategory = c } label: {
            Text(title).font(.caption).padding(.horizontal, 10).padding(.vertical, 6)
                .background(selectedCategory == c ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.12))
                .clipShape(Capsule())
        }.buttonStyle(.plain)
    }
    var body: some View {
        Group {
            if let p = project {
                VStack(spacing: 0) {
                    Picker("视图", selection: $mode) { Text("设定").tag(0); Text("时间线").tag(1) }
                        .pickerStyle(.segmented).padding(.horizontal)
                    if mode == 0 { entriesContent(p) } else { WorldBuilderTimelineView(entries: p.entries) }
                }
            } else { Text("项目已删除") }
        }
        .navigationTitle(project?.title ?? "世界观")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: Binding(get: { store.query }, set: { store.query = $0 }), prompt: "搜索设定名称 / 描述 / 标签")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { showingAI = true } label: { Label("AI 生成设定", systemImage: "sparkles") }
                    Button { showingProjectEdit = true } label: { Label("编辑世界观", systemImage: "pencil") }
                    Button(role: .destructive) { store.deleteProject(projectID) } label: { Label("删除世界观", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $showingEntryEditor) { WorldBuilderEntryEditorView(store: store, projectID: projectID, entry: editingEntry) }
        .sheet(isPresented: $showingAI) { WorldBuilderAIView(store: store, projectID: projectID, targetEntryID: nil) }
        .sheet(isPresented: $showingProjectEdit) { WorldBuilderProjectEditorView(store: store, project: project) }
    }
    private func entriesContent(_ p: WorldBuilderProject) -> some View {
        List {
            Section("分类筛选") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        categoryChip(nil, "全部")
                        ForEach(WorldBuilderCategory.allCases) { c in categoryChip(c, c.rawValue) }
                    }.padding(.vertical, 2)
                }
                if !tagOptions.isEmpty {
                    Menu {
                        Button { store.tagFilter = "" } label: { Text("全部标签") }
                        ForEach(tagOptions, id: \.self) { t in Button { store.tagFilter = t } label: { Text(t) } }
                    } label: { Label(store.tagFilter.isEmpty ? "标签：全部" : "标签：\(store.tagFilter)", systemImage: "tag") }
                }
            }
            Section("设定条目（\(filtered(p).count)）") {
                ForEach(filtered(p)) { entry in
                    NavigationLink {
                        WorldBuilderEntryDetailView(store: store, projectID: projectID, entryID: entry.id)
                    } label: { WorldBuilderEntryRow(entry: entry) }
                }
                .onDelete { idx in
                    let current = filtered(p)
                    for i in idx { store.deleteEntry(projectID: projectID, entryID: current[i].id) }
                }
                Button { editingEntry = nil; showingEntryEditor = true } label: {
                    Label("新增设定条目", systemImage: "plus.circle")
                }
            }
        }
    }
}
struct WorldBuilderEntryRow: View {
    let entry: WorldBuilderEntry
    var body: some View {
        HStack(spacing: 10) {
            Text(entry.category.symbol).font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name).font(.headline)
                Text(entry.category.rawValue + (entry.time.isEmpty ? "" : " · \(entry.time)")).font(.caption).foregroundStyle(.secondary)
                if !entry.tags.isEmpty {
                    Text(entry.tags.joined(separator: " · ")).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                }
            }
            Spacer()
            if !entry.relatedIDs.isEmpty { Image(systemName: "link").foregroundStyle(.blue).font(.caption) }
        }.padding(.vertical, 2)
    }
}
// MARK: - 设定详情 + 关联高亮
struct WorldBuilderEntryDetailView: View {
    @ObservedObject var store: WorldBuilderStore
    let projectID: UUID
    let entryID: UUID
    @State private var showingEditor = false
    @State private var showingAI = false
    private var entry: WorldBuilderEntry? {
        guard let p = store.project(byID: projectID) else { return nil }
        return WorldBuilderRelations.byID(entryID, in: p.entries)
    }
    private var neighbors: [WorldBuilderEntry] {
        guard let e = entry, let p = store.project(byID: projectID) else { return [] }
        return WorldBuilderRelations.neighbors(of: e, in: p.entries)
    }
    var body: some View {
        Group {
            if let e = entry {
                List {
                    Section("设定详情") {
                        HStack(spacing: 8) { Text(e.category.symbol).font(.title2); Text(e.name).font(.title2.bold()) }
                        Text(e.category.rawValue).font(.caption).foregroundStyle(.secondary)
                        if !e.time.isEmpty { Label(e.time, systemImage: "calendar").font(.subheadline).foregroundStyle(.secondary) }
                        Text(e.desc.isEmpty ? "暂无描述" : e.desc).font(.body)
                    }
                    if !e.tags.isEmpty {
                        Section("标签") {
                            HStack(spacing: 6) {
                                ForEach(e.tags, id: \.self) { t in
                                    Text(t).font(.caption).padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                                }
                            }
                        }
                    }
                    Section("关联条目（\(neighbors.count)）") {
                        if neighbors.isEmpty { Text("暂无关联，去编辑里添加引用吧").foregroundStyle(.secondary) }
                        ForEach(neighbors) { n in
                            HStack(spacing: 8) {
                                Text(n.category.symbol)
                                VStack(alignment: .leading, spacing: 2) { Text(n.name).font(.subheadline); Text(n.category.rawValue).font(.caption2).foregroundStyle(.secondary) }
                                Spacer()
                                if e.relatedIDs.contains(n.id) {
                                    Image(systemName: "arrow.right.circle.fill").foregroundStyle(.blue).help("本条目引用")
                                }
                                if n.relatedIDs.contains(e.id) {
                                    Image(systemName: "arrow.left.circle.fill").foregroundStyle(.green).help("被该条目引用")
                                }
                            }
                        }
                    }
                }
            } else { Text("条目已删除") }
        }
        .navigationTitle(entry?.name ?? "设定")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack {
                    Button { showingAI = true } label: { Image(systemName: "sparkles") }
                    Button { showingEditor = true } label: { Image(systemName: "pencil") }
                }
            }
        }
        .sheet(isPresented: $showingEditor) { WorldBuilderEntryEditorView(store: store, projectID: projectID, entry: entry) }
        .sheet(isPresented: $showingAI) { WorldBuilderAIView(store: store, projectID: projectID, targetEntryID: entryID) }
    }
}
// MARK: - 时间线（历史事件按 year 排序）
struct WorldBuilderTimelineView: View {
    let entries: [WorldBuilderEntry]
    private var events: [WorldBuilderEntry] { WorldBuilderRelations.sortedEvents(in: entries) }
    var body: some View {
        List {
            if events.isEmpty {
                Text("还没有历史事件。在「设定」中新增一个「历史事件」类别的条目即可显示时间线。").foregroundStyle(.secondary)
            } else {
                ForEach(events) { e in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 2) {
                            Circle().fill(Color.accentColor).frame(width: 10, height: 10)
                            Rectangle().fill(Color.accentColor.opacity(0.4)).frame(width: 2)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(e.time.isEmpty ? "时间未定" : e.time).font(.caption).foregroundStyle(.secondary)
                            Text(e.name).font(.headline)
                            Text(e.desc).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 4)
                }
            }
        }
    }
}
// MARK: - 项目编辑器（新建 / 编辑）
struct WorldBuilderProjectEditorView: View {
    @ObservedObject var store: WorldBuilderStore
    let project: WorldBuilderProject?
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var summary = ""
    @State private var emoji = "🌌"
    @State private var genre: WorldBuilderGenre = .fantasy
    init(store: WorldBuilderStore, project: WorldBuilderProject?) {
        self.store = store; self.project = project
        _title = State(initialValue: project?.title ?? "")
        _summary = State(initialValue: project?.summary ?? "")
        _emoji = State(initialValue: project?.coverEmoji ?? "🌌")
        _genre = State(initialValue: project?.genre ?? .fantasy)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("封面 Emoji") {
                    HStack(spacing: 10) {
                        TextField("Emoji", text: $emoji).font(.title)
                        ForEach(["🌌", "⚔️", "🚀", "🔮", "🕵️", "🏙️"], id: \.self) { e in
                            Button { emoji = e } label: { Text(e).font(.title2) }.buttonStyle(.plain)
                        }
                    }
                }
                Section("基本信息") {
                    TextField("书名", text: $title)
                    Picker("类型", selection: $genre) { ForEach(WorldBuilderGenre.allCases) { Text($0.rawValue).tag($0) } }
                    TextField("一句话简介", text: $summary)
                }
            }
            .navigationTitle(project == nil ? "新建世界观" : "编辑世界观")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.saveProject(id: project?.id, title: title, summary: summary, emoji: emoji, genre: genre)
                        dismiss()
                    }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
// MARK: - 设定条目编辑器（新建 / 编辑 + 引用关联）
struct WorldBuilderEntryEditorView: View {
    @ObservedObject var store: WorldBuilderStore
    let projectID: UUID
    let entry: WorldBuilderEntry?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var category: WorldBuilderCategory = .character
    @State private var desc = ""
    @State private var tagsText = ""
    @State private var time = ""
    @State private var yearString = "0"
    @State private var relatedIDs: [UUID] = []
    init(store: WorldBuilderStore, projectID: UUID, entry: WorldBuilderEntry?) {
        self.store = store; self.projectID = projectID; self.entry = entry
        _name = State(initialValue: entry?.name ?? "")
        _category = State(initialValue: entry?.category ?? .character)
        _desc = State(initialValue: entry?.desc ?? "")
        _tagsText = State(initialValue: entry?.tags.joined(separator: "、") ?? "")
        _time = State(initialValue: entry?.time ?? "")
        _yearString = State(initialValue: String(entry?.year ?? 0))
        _relatedIDs = State(initialValue: entry?.relatedIDs ?? [])
    }
    private var availableEntries: [WorldBuilderEntry] {
        guard let p = store.project(byID: projectID) else { return [] }
        return p.entries.filter { $0.id != entry?.id }
    }
    private var parsedTags: [String] {
        tagsText.components(separatedBy: CharacterSet(charactersIn: "、,，"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("基本") {
                    TextField("名称", text: $name)
                    Picker("分类", selection: $category) { ForEach(WorldBuilderCategory.allCases) { Text($0.rawValue).tag($0) } }
                    TextField("描述", text: $desc, axis: .vertical).lineLimit(3...8)
                }
                Section("标签") { TextField("用 、 分隔，如：主角、骑士", text: $tagsText) }
                Section("时间线（仅历史事件）") {
                    TextField("时间显示，如：纪元 12 年", text: $time)
                    TextField("排序年份（负数表示纪元前）", text: $yearString).keyboardType(.numbersAndPunctuation)
                }
                Section("关联条目（引用其它设定）") {
                    if availableEntries.isEmpty { Text("还没有其它设定可供关联").foregroundStyle(.secondary) }
                    else {
                        ForEach(availableEntries) { other in
                            Button {
                                if relatedIDs.contains(other.id) { relatedIDs.removeAll { $0 == other.id } }
                                else { relatedIDs.append(other.id) }
                            } label: {
                                HStack {
                                    Text(other.category.symbol); Text(other.name); Spacer()
                                    if relatedIDs.contains(other.id) { Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue) }
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle(entry == nil ? "新增设定" : "编辑设定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.saveEntry(projectID: projectID, entryID: entry?.id, name: name, category: category,
                                        desc: desc, tags: parsedTags, time: time, year: Int(yearString) ?? 0)
                        dismiss()
                    }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
// MARK: - AI 设定生成（角色 / 地点 / 法则专属 prompt）
struct WorldBuilderAIView: View {
    @ObservedObject var store: WorldBuilderStore
    let projectID: UUID
    var targetEntryID: UUID? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var keyword = ""
    @State private var category: WorldBuilderCategory = .character
    @State private var result = ""
    @State private var busy = false
    var body: some View {
        NavigationStack {
            Form {
                Section("生成参数") {
                    TextField("关键词，如：被诅咒的王城", text: $keyword)
                    Picker("设定类型", selection: $category) { ForEach(WorldBuilderCategory.allCases) { Text($0.rawValue).tag($0) } }
                }
                Section {
                    Button { generate() } label: { Label(busy ? "生成中…" : "AI 生成设定草案", systemImage: "sparkles") }
                        .disabled(busy || keyword.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Section("草案（可编辑）") {
                    TextEditor(text: $result).frame(minHeight: 150)
                    Text("网络或接口失败时自动使用本地模板，离线也能生成示例文本。").font(.caption).foregroundStyle(.secondary)
                }
                Section("应用") {
                    Button("填入当前设定描述") { apply() }.disabled(result.isEmpty || targetEntryID == nil)
                    Button("创建为新设定条目") { createEntry() }.disabled(result.isEmpty)
                }
            }
            .navigationTitle("AI 设定生成")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
    private func generate() {
        busy = true
        Task { @MainActor in
            let text = await WorldBuilderAIService.generate(keyword: keyword, category: category)
            result = text; busy = false
            store.status = "AI 草案已生成（角色/地点/法则使用专属 prompt，失败时本地降级）"
        }
    }
    private func apply() {
        guard let eid = targetEntryID else { return }
        store.updateEntryDesc(projectID: projectID, entryID: eid, desc: result); dismiss()
    }
    private func createEntry() {
        let n = keyword.trimmingCharacters(in: .whitespaces)
        store.addEntryFromAI(projectID: projectID, name: n.isEmpty ? "AI 设定" : n, category: category, desc: result)
        dismiss()
    }
}
// MARK: - JSON 导入 / 导出（纯 SwiftUI + Foundation）
struct WorldBuilderIOView: View {
    @ObservedObject var store: WorldBuilderStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextEditor(text: $text).font(.system(.caption, design: .monospaced))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3), lineWidth: 1))
                HStack(spacing: 12) {
                    Button("导出全部") { text = store.exportJSON() }
                    Button("导入替换") {
                        store.status = store.importJSON(text) ? "导入成功：已载入 \(store.projects.count) 个世界观" : "导入失败：JSON 格式不正确"
                    }
                }
                Text("可长按文本框复制导出的 JSON，或从剪贴板粘贴后导入。").font(.caption).foregroundStyle(.secondary)
            }.padding()
            .navigationTitle("JSON 导入 / 导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
