import SwiftUI

// MARK: - 时间轴日记主界面（可无参初始化：TimelineJournalView()）
struct TimelineJournalView: View {
    @StateObject private var core = TimelineJournalCore()

    @State private var searchText = ""
    @State private var isComposePresented = false
    @State private var editingEntry: TJMJournalEntry?
    @State private var isExportPresented = false
    @State private var exportedText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    streakCard
                    moodStatsCard
                    timelineSection
                }
                .padding()
            }
            .searchable(text: $searchText, prompt: "搜索标题、正文、标签或图片描述")
            .navigationTitle("时间轴日记")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editingEntry = nil
                        isComposePresented = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        exportedText = core.exportJSON()
                        isExportPresented = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
            .sheet(isPresented: $isComposePresented) {
                TJComposeView(core: core, entry: editingEntry)
            }
            .sheet(isPresented: $isExportPresented) {
                TJExportView(text: exportedText)
            }
        }
    }

    // MARK: 连续记录天数卡片
    private var streakCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("连续记录").font(.caption).foregroundStyle(.secondary)
                Text("\(core.currentStreak()) 天")
                    .font(.title2)
                    .bold()
            }
            Spacer()
            Image(systemName: "flame.fill")
                .font(.title)
                .foregroundStyle(.orange)
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.orange.opacity(0.12)))
    }

    // MARK: 心情分布统计卡（纯自绘柱状图，避免 Charts API 差异）
    private var moodStatsCard: some View {
        let distribution = core.moodDistribution()
        let maxCount = distribution.values.max() ?? 1
        return VStack(alignment: .leading, spacing: 12) {
            Text("心情分布")
                .font(.headline)

            ForEach(TJMMood.allCases) { (mood: TJMMood) in
                let count = distribution[mood] ?? 0
                HStack(spacing: 8) {
                    Text(mood.emoji)
                    Text(mood.label)
                        .font(.subheadline)
                        .frame(width: 36, alignment: .leading)
                    GeometryReader { (geometry: GeometryProxy) in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.gray.opacity(0.15))
                            Capsule()
                                .fill(mood.color)
                                .frame(width: max(4, geometry.size.width * CGFloat(count) / CGFloat(max(1, maxCount))))
                        }
                    }
                    .frame(height: 12)
                    Text("\(count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 20, alignment: .trailing)
                }
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.gray.opacity(0.10)))
    }

    // MARK: 时间线列表
    private var timelineSection: some View {
        let visible = core.search(query: searchText)
        let groups = core.dateGroups(entries: visible)
        return VStack(alignment: .leading, spacing: 12) {
            Text("时间线")
                .font(.headline)

            if groups.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "book.closed")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(searchText.isEmpty ? "还没有日记，点击右上角 + 开始记录吧" : "没有匹配的日记")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding()
            } else {
                ForEach(groups) { (group: TJMDateGroup) in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        ForEach(group.entries) { (entry: TJMJournalEntry) in
                            entryRow(entry)
                        }
                    }
                }
            }
        }
    }

    // MARK: 单条日记行
    private func entryRow(_ entry: TJMJournalEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(entry.mood.emoji)
                .font(.title2)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title)
                    .font(.headline)
                if !entry.body.isEmpty {
                    Text(entry.body)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if !entry.tags.isEmpty {
                    Text(entry.tags.map { (tag: String) in "#" + tag }.joined(separator: " "))
                        .font(.caption)
                        .foregroundStyle(.blue)
                }
                if !entry.imageNotes.isEmpty {
                    Text("图片 \(entry.imageNotes.count) 张")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.08)))
        .contentShape(Rectangle())
        .onTapGesture {
            editingEntry = entry
            isComposePresented = true
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                core.deleteEntry(id: entry.id)
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                editingEntry = entry
                isComposePresented = true
            } label: {
                Label("编辑", systemImage: "pencil")
            }
            .tint(.blue)
        }
    }
}

// MARK: - 写日记 / 编辑日记表单
struct TJComposeView: View {
    @ObservedObject var core: TimelineJournalCore
    let entry: TJMJournalEntry?

    @State private var title: String
    @State private var bodyText: String
    @State private var mood: TJMMood
    @State private var tagsText: String
    @State private var imageNotes: [TJMImageNote]
    @State private var newImageNote = ""
    @Environment(\.dismiss) private var dismiss

    init(core: TimelineJournalCore, entry: TJMJournalEntry?) {
        self.core = core
        self.entry = entry
        _title = State(initialValue: entry?.title ?? "")
        _bodyText = State(initialValue: entry?.body ?? "")
        _mood = State(initialValue: entry?.mood ?? .joy)
        _tagsText = State(initialValue: entry?.tags.joined(separator: ",") ?? "")
        _imageNotes = State(initialValue: entry?.imageNotes ?? [])
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("标题")) {
                    TextField("给今天起个标题", text: $title)
                }
                Section(header: Text("正文")) {
                    TextEditor(text: $bodyText)
                        .frame(minHeight: 120)
                }
                Section(header: Text("今天的心情")) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 12) {
                        ForEach(TJMMood.allCases) { (item: TJMMood) in
                            Button {
                                mood = item
                            } label: {
                                VStack(spacing: 4) {
                                    Text(item.emoji)
                                        .font(.title2)
                                    Text(item.label)
                                        .font(.caption)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(8)
                                .background(
                                    RoundedRectangle(cornerRadius: 10)
                                        .fill(item == mood ? item.color.opacity(0.25) : Color.gray.opacity(0.08))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section(header: Text("标签"), footer: Text("用逗号分隔多个标签")) {
                    TextField("例如：工作, 阅读, 旅行", text: $tagsText)
                }
                Section(header: Text("图片附件描述"), footer: Text("仅记录图片的文字描述作为占位")) {
                    ForEach(imageNotes) { (note: TJMImageNote) in
                        HStack {
                            Image(systemName: "photo")
                            TextField("图片描述", text: binding(for: note))
                        }
                    }
                    HStack {
                        TextField("添加一张图片的描述", text: $newImageNote)
                        Button("添加") {
                            let trimmed = newImageNote.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            imageNotes.append(TJMImageNote(note: trimmed))
                            newImageNote = ""
                        }
                    }
                }
            }
            .navigationTitle(entry == nil ? "写日记" : "编辑日记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { saveEntry() }
                }
            }
        }
    }

    private func binding(for note: TJMImageNote) -> Binding<String> {
        Binding<String>(
            get: {
                guard let index = imageNotes.firstIndex(where: { (item: TJMImageNote) in item.id == note.id }) else {
                    return ""
                }
                return imageNotes[index].note
            },
            set: { (newValue: String) in
                guard let index = imageNotes.firstIndex(where: { (item: TJMImageNote) in item.id == note.id }) else {
                    return
                }
                imageNotes[index].note = newValue
            }
        )
    }

    private func saveEntry() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        let parsedTags = tagsText.split(separator: ",").map { (piece: Substring) in
            String(piece).trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { (tag: String) in !tag.isEmpty }

        let validNotes = imageNotes.filter { (note: TJMImageNote) in
            !note.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        if let existing = entry {
            var updated = existing
            updated.title = trimmedTitle
            updated.body = bodyText
            updated.mood = mood
            updated.tags = parsedTags
            updated.imageNotes = validNotes
            core.updateEntry(updated)
        } else {
            core.addEntry(
                title: trimmedTitle,
                body: bodyText,
                mood: mood,
                tags: parsedTags,
                imageNotes: validNotes
            )
        }
        dismiss()
    }
}

// MARK: - JSON 导出展示
struct TJExportView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.footnote)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("导出 JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
