import SwiftUI

// MARK: - 主视图

/// 抽认卡学习主入口：卡组列表，支持新建卡组并进入卡组详情。
struct FlashcardView: View {
    @StateObject private var store = FlashcardStore()
    @State private var showAddDeck = false
    @State private var newDeckName = ""

    var body: some View {
        NavigationStack {
            Group {
                if store.decks.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "rectangle.on.rectangle.angled")
                            .font(.system(size: 48))
                            .foregroundStyle(.blue)
                        Text("还没有卡组").font(.title3.bold())
                        Text("点击右上角 + 创建第一个卡组").font(.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    List {
                        Section {
                            ForEach(store.decks) { deck in
                                NavigationLink(value: deck.id) {
                                    FlashcardDeckRow(deck: deck, due: store.dueCount(in: deck))
                                }
                            }
                            .onDelete { offsets in
                                let ids = offsets.compactMap { index in
                                    store.decks.indices.contains(index) ? store.decks[index].id : nil
                                }
                                for id in ids {
                                    store.deleteDeck(id: id)
                                }
                            }
                        } header: {
                            Text("我的卡组（今日待复习 \(store.totalDueCount) 张）")
                        }
                    }
                }
            }
            .navigationTitle("抽认卡学习")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddDeck = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .alert("新建卡组", isPresented: $showAddDeck) {
                TextField("例如：日语单词", text: $newDeckName)
                Button("取消", role: .cancel) { newDeckName = "" }
                Button("创建") {
                    let name = newDeckName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty {
                        store.addDeck(name: name)
                    }
                    newDeckName = ""
                }
            } message: {
                Text("创建后可添加卡片并开始复习")
            }
            .navigationDestination(for: UUID.self) { deckID in
                FlashcardDeckDetailView(store: store, deckID: deckID)
            }
        }
    }
}

// MARK: - 卡组行

private struct FlashcardDeckRow: View {
    let deck: FlashcardDeck
    let due: Int

    var body: some View {
        HStack(spacing: 14) {
            Text(deck.emoji).font(.title)
            VStack(alignment: .leading, spacing: 4) {
                Text(deck.name).font(.headline)
                Text("共 \(deck.cards.count) 张卡片")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if due > 0 {
                Text("待复习 \(due)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.orange.opacity(0.18)))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 卡组详情

private struct FlashcardDeckDetailView: View {
    @ObservedObject var store: FlashcardStore
    let deckID: UUID

    @State private var showStudy = false
    @State private var showCardEditor = false
    @State private var showExport = false
    @State private var showImport = false
    @State private var importText = ""
    @State private var importMessage: String?
    @State private var editingCard: FlashcardCard?

    private var deck: FlashcardDeck? {
        store.deck(withID: deckID)
    }

    var body: some View {
        Group {
            if let deck = deck {
                List {
                    Section {
                        Button {
                            showStudy = true
                        } label: {
                            HStack {
                                Image(systemName: "brain.head.profile").font(.title3)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("开始学习").font(.headline)
                                    Text("今日待复习 \(store.dueCount(in: deck)) 张")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(deck.cards.isEmpty)
                    }

                    Section {
                        ForEach(deck.cards) { card in
                            NavigationLink {
                                FlashcardCardEditorView(
                                    store: store,
                                    deckID: deckID,
                                    editing: card
                                )
                            } label: {
                                FlashcardCardRow(card: card)
                            }
                        }
                        .onDelete { offsets in
                            store.deleteCards(deckID: deckID, at: offsets)
                        }

                        Button {
                            editingCard = nil
                            showCardEditor = true
                        } label: {
                            Label("添加卡片", systemImage: "plus.circle.fill")
                        }
                    } header: {
                        Text("卡片（\(deck.cards.count)）")
                    }
                }
            } else {
                ContentUnavailableViewCompat(text: "卡组不存在或已删除")
            }
        }
        .navigationTitle(deck?.name ?? "卡组")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showImport = true
                        importText = ""
                    } label: {
                        Label("导入 JSON", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        showExport = true
                    } label: {
                        Label("导出 JSON", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showStudy) {
            if let deck = deck {
                FlashcardStudyView(store: store, deckID: deck.id)
            }
        }
        .sheet(isPresented: $showCardEditor) {
            FlashcardCardEditorView(store: store, deckID: deckID, editing: editingCard)
        }
        .sheet(isPresented: $showExport) {
            FlashcardExportView(text: store.exportJSON())
        }
        .alert("导入卡组 JSON", isPresented: $showImport) {
            TextField("粘贴 JSON 文本", text: $importText, axis: .vertical)
                .lineLimit(4...)
            Button("取消", role: .cancel) { importText = "" }
            Button("导入") {
                let ok = store.importJSON(importText)
                importMessage = ok ? "导入成功，已追加到卡组列表" : "导入失败，请检查 JSON 格式"
                importText = ""
            }
        } message: {
            Text("将导出得到的 JSON 粘贴到此处")
        }
        .alert(
            "导入结果",
            isPresented: Binding(
                get: { importMessage != nil },
                set: { if !$0 { importMessage = nil } }
            )
        ) {
            Button("好的", role: .cancel) {}
        } message: {
            Text(importMessage ?? "")
        }
    }
}

private struct FlashcardCardRow: View {
    let card: FlashcardCard

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(card.question)
                .font(.body.weight(.medium))
                .lineLimit(2)
            HStack(spacing: 8) {
                if !card.tag.isEmpty {
                    Text(card.tag)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.blue.opacity(0.12)))
                        .foregroundStyle(.blue)
                }
                Text(card.isDue ? "待复习" : reviewText(card.nextReviewDate))
                    .font(.caption)
                    .foregroundColor(card.isDue ? Color.orange : Color.gray)
            }
        }
        .padding(.vertical, 2)
    }

    private func reviewText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "M月d日"
        return "下次复习 " + formatter.string(from: date)
    }
}

private struct ContentUnavailableViewCompat: View {
    let text: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray").font(.largeTitle).foregroundStyle(.secondary)
            Text(text).foregroundStyle(.secondary)
        }
    }
}

// MARK: - 学习会话

private struct FlashcardStudyView: View {
    @ObservedObject var store: FlashcardStore
    let deckID: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var queue: [FlashcardCard] = []
    @State private var index = 0
    @State private var flipped = false
    @State private var knownCount = 0
    @State private var unknownCount = 0
    @State private var finished = false

    private var currentCard: FlashcardCard? {
        guard index < queue.count else { return nil }
        return queue[index]
    }

    var body: some View {
        NavigationStack {
            Group {
                if finished {
                    FlashcardResultView(
                        known: knownCount,
                        unknown: unknownCount,
                        retry: resetSession
                    )
                } else if let card = currentCard {
                    VStack(spacing: 24) {
                        HStack {
                            Text("第 \(index + 1) / \(queue.count) 张")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("等级 \(card.level + 1)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal)

                        FlashcardFlipView(card: card, flipped: $flipped)

                        if flipped {
                            HStack(spacing: 16) {
                                Button {
                                    grade(false)
                                } label: {
                                    Text("不认识")
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.bordered)
                                .tint(.orange)

                                Button {
                                    grade(true)
                                } label: {
                                    Text("认识")
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.green)
                            }
                            .padding(.horizontal)
                        } else {
                            Text("轻点卡片查看答案")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.top)
                } else {
                    ContentUnavailableViewCompat(text: "该卡组暂无卡片")
                }
            }
            .navigationTitle("学习模式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear(perform: prepareQueue)
        }
    }

    private func prepareQueue() {
        guard queue.isEmpty, let deck = store.deck(withID: deckID) else { return }
        let due = store.dueCards(in: deck)
        queue = due.isEmpty ? deck.cards : due
    }

    private func resetSession() {
        queue = []
        index = 0
        flipped = false
        knownCount = 0
        unknownCount = 0
        finished = false
        prepareQueue()
    }

    private func grade(_ known: Bool) {
        guard let card = currentCard else { return }
        store.grade(cardID: card.id, in: deckID, known: known)
        if known { knownCount += 1 } else { unknownCount += 1 }
        flipped = false
        if index + 1 < queue.count {
            index += 1
        } else {
            finished = true
        }
    }
}

// MARK: - 翻卡动画

private struct FlashcardFlipView: View {
    let card: FlashcardCard
    @Binding var flipped: Bool

    var body: some View {
        ZStack {
            cardFace(
                caption: "正面 · 问题",
                text: card.question,
                footer: card.tag.isEmpty ? "点击翻转查看答案" : "标签：\(card.tag)"
            )
            .opacity(flipped ? 0 : 1)

            cardFace(
                caption: "背面 · 答案",
                text: card.answer,
                footer: "再次点击翻回正面"
            )
            .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
            .opacity(flipped ? 1 : 0)
        }
        .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0))
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: flipped)
        .onTapGesture { flipped.toggle() }
        .padding(.horizontal)
    }

    @ViewBuilder
    private func cardFace(caption: String, text: String, footer: String) -> some View {
        VStack(spacing: 14) {
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(text)
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            Spacer(minLength: 8)
            Text(footer)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 260)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(
                    LinearGradient(
                        colors: [Color.blue.opacity(0.16), Color.purple.opacity(0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(Color.blue.opacity(0.25), lineWidth: 1)
        )
    }
}

// MARK: - 学习结果

private struct FlashcardResultView: View {
    let known: Int
    let unknown: Int
    let retry: () -> Void

    private var total: Int {
        known + unknown
    }

    private var accuracy: Int {
        guard total > 0 else { return 0 }
        return Int(Double(known) / Double(total) * 100)
    }

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: accuracy >= 60 ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                .font(.system(size: 64))
                .foregroundColor(accuracy >= 60 ? Color.green : Color.orange)

            Text("学习完成").font(.title.bold())

            VStack(spacing: 10) {
                Text("正确率 \(accuracy)%")
                    .font(.title2.weight(.semibold))
                Text("认识 \(known) 张 · 不认识 \(unknown) 张")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("共复习 \(total) 张卡片")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                retry()
            } label: {
                Text("再学一轮").frame(maxWidth: 240)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}

// MARK: - 卡片编辑器

private struct FlashcardCardEditorView: View {
    @ObservedObject var store: FlashcardStore
    let deckID: UUID
    let editing: FlashcardCard?

    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var answer = ""
    @State private var tag = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("正面") {
                    TextField("输入问题或单词", text: $question, axis: .vertical)
                        .lineLimit(3...)
                }
                Section("背面") {
                    TextField("输入答案或释义", text: $answer, axis: .vertical)
                        .lineLimit(3...)
                }
                Section("标签（可选）") {
                    TextField("例如：动词、Swift", text: $tag)
                }
            }
            .navigationTitle(editing == nil ? "添加卡片" : "编辑卡片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                }
            }
            .onAppear {
                if let editing = editing {
                    question = editing.question
                    answer = editing.answer
                    tag = editing.tag
                }
            }
        }
    }

    private func save() {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !a.isEmpty else { return }
        if let editing = editing {
            store.updateCard(deckID: deckID, cardID: editing.id, question: q, answer: a, tag: tag)
        } else {
            store.addCard(deckID: deckID, question: q, answer: a, tag: tag)
        }
        dismiss()
    }
}

// MARK: - 导出与分享

private struct FlashcardExportView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ScrollView {
                    Text(text)
                        .font(.footnote)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                }

                ShareLink(item: text) {
                    Label("分享 JSON", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal)
            }
            .navigationTitle("导出卡组")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
