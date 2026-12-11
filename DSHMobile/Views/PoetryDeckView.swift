import SwiftUI

// MARK: - 根视图
struct PoetryDeckView: View {
    @StateObject private var store = PoetryDeckStore()
    @State private var tab: Tab = .library
    enum Tab: String, CaseIterable, Identifiable {
        case library = "卡片库", daily = "每日一签", review = "复习", fill = "填空"
        var id: String { rawValue }
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("模块", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).padding(.horizontal)
                switch tab {
                case .library: PoetryDeckLibraryView(store: store)
                case .daily: PoetryDeckDailyView(store: store)
                case .review: PoetryDeckReviewView(store: store)
                case .fill: PoetryDeckFillView(store: store)
                }
            }.navigationTitle("诗词成语积累").navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - 卡片库
struct PoetryDeckLibraryView: View {
    @ObservedObject var store: PoetryDeckStore
    @State private var search = ""
    @State private var favoritesOnly = false
    @State private var showEditor = false
    @State private var editingCard: PoetryDeckCard?
    private var filtered: [PoetryDeckCard] {
        let base = store.filteredCards(search: search)
        return favoritesOnly ? base.filter { store.isFavorite($0) } : base
    }
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField("搜索标题 / 作者 / 正文", text: $search)
                if !search.isEmpty { Button("清除") { search = "" }.font(.caption) }
            }.textFieldStyle(.roundedBorder).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("全部", selected: store.selectedTag == nil && !favoritesOnly) {
                        store.selectedTag = nil; favoritesOnly = false
                    }
                    chip("仅收藏", selected: favoritesOnly) { favoritesOnly.toggle() }
                    ForEach(store.allTags(), id: \.self) { tag in
                        chip(tag, selected: store.selectedTag == tag) {
                            store.selectedTag = (store.selectedTag == tag) ? nil : tag
                            favoritesOnly = false
                        }
                    }
                }.padding(.horizontal)
            }
            List {
                ForEach(filtered) { card in
                    NavigationLink { PoetryDeckCardDetailView(card: card, store: store) } label: {
                        PoetryDeckCardRow(card: card, store: store)
                    }
                }.onDelete { set in
                    for p in set.sorted().reversed() {
                        if p < filtered.count { store.deleteCard(filtered[p]) }
                    }
                }
            }.listStyle(.plain)
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { editingCard = nil; showEditor = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showEditor) { PoetryDeckEditorView(store: store, editing: editingCard) }
    }
    @ViewBuilder
    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline).padding(.horizontal, 12).padding(.vertical, 6)
                .background(selected ? Color.blue : Color.gray.opacity(0.15))
                .foregroundColor(selected ? .white : .primary).cornerRadius(16)
        }.buttonStyle(.plain)
    }
}

// MARK: - 卡片行与详情
struct PoetryDeckCardRow: View {
    let card: PoetryDeckCard
    @ObservedObject var store: PoetryDeckStore
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: card.kind == .poem ? "book.closed" : "character.book.closed")
                .foregroundColor(card.kind == .poem ? .blue : .orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(card.title).font(.headline)
                Text("\(card.author) · \(card.dynasty)").font(.caption).foregroundColor(.secondary)
                Text(card.body).font(.subheadline).lineLimit(2).foregroundColor(.secondary)
            }
            Spacer()
            VStack(spacing: 6) {
                if store.isMastered(card) { Image(systemName: "checkmark.circle.fill").foregroundColor(.green) }
                if store.isFavorite(card) { Image(systemName: "star.fill").foregroundColor(.yellow) }
            }
        }.padding(.vertical, 4)
    }
}

struct PoetryDeckCardDetailView: View {
    let card: PoetryDeckCard
    @ObservedObject var store: PoetryDeckStore
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(card.title).font(.largeTitle).bold()
                    Spacer()
                    Button { store.toggleFavorite(card) } label: {
                        Image(systemName: store.isFavorite(card) ? "star.fill" : "star")
                            .font(.title2).foregroundColor(.yellow)
                    }
                }
                Text("\(card.author) · \(card.dynasty)").font(.subheadline).foregroundColor(.secondary)
                Divider()
                section(card.kind == .poem ? "正文" : "释义", card.body)
                section(card.kind == .poem ? "赏析" : "例句", card.appreciation)
                if !card.tags.isEmpty { section("标签", card.tags.joined(separator: "、")) }
                if let s = store.reviewStats[card.id.uuidString] {
                    Text("复习：\(s.correct)/\(s.attempts) 次答对").font(.caption).foregroundColor(.secondary)
                }
                Button { store.toggleMastered(card) } label: {
                    Label(store.isMastered(card) ? "取消掌握标记" : "标记为已掌握",
                          systemImage: store.isMastered(card) ? "checkmark.circle.fill" : "circle")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent)
            }.padding()
        }
        .navigationTitle(card.kind == .poem ? "诗词详情" : "成语详情")
        .navigationBarTitleDisplayMode(.inline)
    }
    @ViewBuilder
    private func section(_ t: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t).font(.headline).foregroundColor(.blue)
            Text(text).font(.body)
        }
    }
}

// MARK: - 新建 / 编辑
struct PoetryDeckEditorView: View {
    @ObservedObject var store: PoetryDeckStore
    @Environment(\.dismiss) private var dismiss
    let editing: PoetryDeckCard?
    @State private var kind: PoetryDeckCardKind = .poem
    @State private var title = ""
    @State private var author = ""
    @State private var dynasty = ""
    @State private var bodyText = ""
    @State private var appreciation = ""
    @State private var tagsText = ""
    init(store: PoetryDeckStore, editing: PoetryDeckCard?) {
        _store = ObservedObject(wrappedValue: store)
        self.editing = editing
        if let c = editing {
            _kind = State(initialValue: c.kind); _title = State(initialValue: c.title)
            _author = State(initialValue: c.author); _dynasty = State(initialValue: c.dynasty)
            _bodyText = State(initialValue: c.body); _appreciation = State(initialValue: c.appreciation)
            _tagsText = State(initialValue: c.tags.joined(separator: "、"))
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("卡片类型") {
                    Picker("类型", selection: $kind) {
                        Text("诗词").tag(PoetryDeckCardKind.poem)
                        Text("成语").tag(PoetryDeckCardKind.idiom)
                    }.pickerStyle(.segmented)
                }
                Section("基本信息") {
                    TextField(kind == .poem ? "标题" : "成语", text: $title)
                    TextField(kind == .poem ? "作者" : "拼音", text: $author)
                    TextField(kind == .poem ? "朝代" : "出处", text: $dynasty)
                }
                Section(kind == .poem ? "正文" : "释义") { TextEditor(text: $bodyText).frame(minHeight: 90) }
                Section(kind == .poem ? "赏析" : "例句") { TextEditor(text: $appreciation).frame(minHeight: 70) }
                Section("标签（顿号分隔）") { TextField("如：唐诗、写景", text: $tagsText) }
                Section { Button(editing == nil ? "添加卡片" : "保存修改") { save() } }
            }
            .navigationTitle(editing == nil ? "新建卡片" : "编辑卡片")
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("取消") { dismiss() } } }
        }
    }
    private func save() {
        let tags = tagsText.components(separatedBy: "、")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let card = PoetryDeckCard(id: editing?.id ?? UUID(), kind: kind, title: title, author: author,
                                  dynasty: dynasty, body: bodyText, appreciation: appreciation, tags: tags)
        if editing == nil { store.addCard(card) } else { store.updateCard(card) }
        dismiss()
    }
}

// MARK: - 每日一签
struct PoetryDeckDailyView: View {
    @ObservedObject var store: PoetryDeckStore
    private let today = Date()
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Text("每日一签").font(.title2).bold()
                Text(store.dateKey(today)).font(.caption).foregroundColor(.secondary)
                if let card = store.dailyCard(today) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(card.title).font(.title).bold()
                            Spacer()
                            Image(systemName: card.kind == .poem ? "book.closed" : "character.book.closed")
                                .foregroundColor(.blue)
                        }
                        Text("\(card.author) · \(card.dynasty)").foregroundColor(.secondary)
                        Divider()
                        Text(card.body).font(.body)
                        Divider()
                        Text(card.appreciation).font(.subheadline).foregroundColor(.secondary)
                    }.padding().background(RoundedRectangle(cornerRadius: 16).fill(Color.blue.opacity(0.08)))
                    Button { store.toggleRememberedToday(today) } label: {
                        Label(store.isRememberedToday(today) ? "今日已记住" : "标记已记住",
                              systemImage: store.isRememberedToday(today) ? "checkmark.circle.fill" : "circle")
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                    Divider()
                    Button { Task { await store.generateAI(card) } } label: {
                        Label("生成 AI 赏析", systemImage: "sparkles").frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered).disabled(store.isGeneratingAI)
                    if store.isGeneratingAI {
                        ProgressView("正在生成…")
                    } else if !store.aiText.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("AI 赏析").font(.headline)
                            Text(store.aiText).font(.body)
                        }.padding().background(RoundedRectangle(cornerRadius: 12).fill(Color.purple.opacity(0.08)))
                    }
                } else {
                    Text("卡片库为空，请先添加卡片").foregroundColor(.secondary)
                }
            }.padding()
        }
    }
}

// MARK: - 复习（闪卡翻面）
struct PoetryDeckCardFace: View {
    let card: PoetryDeckCard
    let isBack: Bool
    var body: some View {
        VStack(spacing: 14) {
            Text(isBack ? "答案" : "题目").font(.caption).foregroundColor(.secondary)
            if isBack {
                Text(card.body).font(.title3).multilineTextAlignment(.center)
                Text(card.appreciation).font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
            } else {
                Text(card.title).font(.largeTitle).bold()
                Text("\(card.author) · \(card.dynasty)").foregroundColor(.secondary)
                Text(card.kind == .poem ? "回忆并背诵正文" : "回忆并说出释义")
                    .font(.caption).foregroundColor(.blue)
            }
        }.padding().frame(maxWidth: .infinity, minHeight: 240)
        .background(RoundedRectangle(cornerRadius: 18)
            .fill(isBack ? Color.green.opacity(0.12) : Color.blue.opacity(0.12)))
    }
}

struct PoetryDeckReviewView: View {
    @ObservedObject var store: PoetryDeckStore
    @State private var index = 0
    @State private var flipped = false
    @State private var feedback = ""
    private var queue: [PoetryDeckCard] { store.unmasteredCards() }
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("掌握度 \(Int(store.masteryPercent()))%").font(.subheadline)
                Spacer()
                Text("待复习 \(queue.count) 张").font(.subheadline).foregroundColor(.secondary)
            }.padding(.horizontal)
            if queue.isEmpty {
                Spacer()
                Image(systemName: "checkmark.seal.fill").font(.system(size: 64)).foregroundColor(.green)
                Text("太棒了，全部已掌握！").font(.title3)
                Spacer()
            } else {
                let current = queue[min(index, queue.count - 1)]
                ZStack {
                    PoetryDeckCardFace(card: current, isBack: false).opacity(flipped ? 0 : 1)
                    PoetryDeckCardFace(card: current, isBack: true)
                        .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0)).opacity(flipped ? 1 : 0)
                }
                .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0))
                .onTapGesture { withAnimation(.easeInOut(duration: 0.4)) { flipped.toggle() } }
                .padding(.horizontal)
                Text(flipped ? "再次点击翻回正面" : "点击卡片翻面查看答案")
                    .font(.caption).foregroundColor(.secondary)
                if !feedback.isEmpty { Text(feedback).font(.subheadline).foregroundColor(.blue) }
                HStack(spacing: 20) {
                    Button { answer(current, known: false) } label: {
                        Label("不认识", systemImage: "xmark.circle").frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered).tint(.red)
                    Button { answer(current, known: true) } label: {
                        Label("认识", systemImage: "checkmark.circle").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).tint(.green)
                }.padding(.horizontal)
            }
        }.padding(.top)
    }
    private func answer(_ card: PoetryDeckCard, known: Bool) {
        store.recordReview(card, knew: known)
        if known { store.master(card) }
        feedback = known ? "已标记为掌握" : "没关系，再复习几次"
        flipped = false
        let remaining = store.unmasteredCards().count
        if remaining == 0 { index = 0 }
        else if known { index = min(index, remaining - 1) }
        else { index = (index + 1) % remaining }
    }
}

// MARK: - 填空挑战
struct PoetryDeckFillView: View {
    @ObservedObject var store: PoetryDeckStore
    @State private var task: PoetryDeckFillTask?
    @State private var input = ""
    @State private var result = ""
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("填空正确率 \(Int(store.fillAccuracy()))%").font(.subheadline)
                Spacer()
            }.padding(.horizontal)
            if let task {
                VStack(alignment: .leading, spacing: 14) {
                    Text("请补全下列内容").font(.headline)
                    Text(task.prompt).font(.title3).padding()
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.1)))
                    Text("提示：\(task.hint)").font(.caption).foregroundColor(.secondary)
                    TextField("输入空缺部分", text: $input).textFieldStyle(.roundedBorder).padding(.horizontal)
                    HStack(spacing: 16) {
                        Button("提交") { submit(task) }.buttonStyle(.borderedProminent)
                        Button("换一题") { next() }.buttonStyle(.bordered)
                    }
                    if !result.isEmpty {
                        Text(result).font(.subheadline)
                            .foregroundColor(result.hasPrefix("正确") ? .green : .red)
                    }
                }.padding()
            } else {
                Text("暂无卡片可挑战").foregroundColor(.secondary)
            }
            Spacer()
        }.onAppear { if task == nil { next() } }
    }
    private func next() {
        guard let card = store.cards.randomElement() else { task = nil; return }
        task = store.makeFillTask(card)
        input = ""
        result = ""
    }
    private func submit(_ task: PoetryDeckFillTask) {
        let correct = store.judgeFill(input, answer: task.answer)
        store.recordFill(task.card, correct: correct)
        result = correct ? "正确！" : "答错了，答案是：\(task.answer)"
    }
}
