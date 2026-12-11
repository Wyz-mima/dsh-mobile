import SwiftUI

// MARK: - 根视图

struct RecipeBoxView: View {
    @StateObject private var store = RecipeBoxStore()
    var body: some View {
        TabView {
            RecipeBoxLibraryView(store: store).tabItem { Label("菜谱库", systemImage: "book.fill") }
            RecipeBoxShoppingView(store: store).tabItem { Label("购物清单", systemImage: "cart.fill") }
            RecipeBoxRandomView(store: store).tabItem { Label("今天吃什么", systemImage: "dice.fill") }
            RecipeBoxStatsView(store: store).tabItem { Label("统计", systemImage: "chart.bar.fill") }
        }
    }
}

struct RecipeBoxCover: View {
    let recipe: RecipeBoxRecipe
    var body: some View {
        Group {
            if recipe.usesSymbol { Image(systemName: recipe.cover) } else { Text(recipe.cover) }
        }
    }
}

// MARK: - 菜谱库：搜索 / 筛选 / 收藏置顶

struct RecipeBoxLibraryView: View {
    @ObservedObject var store: RecipeBoxStore
    @State private var searchText = ""
    @State private var category: RecipeBoxCategory?
    @State private var difficulty: RecipeBoxDifficulty?
    @State private var maxMinutes = 0
    @State private var favoritesOnly = false
    @State private var showEditor = false
    @State private var editing: RecipeBoxRecipe?
    private var filtered: [RecipeBoxRecipe] {
        store.recipes.filter { r in
            if favoritesOnly && !r.isFavorite { return false }
            if let c = category, r.category != c { return false }
            if let d = difficulty, r.difficulty != d { return false }
            if maxMinutes > 0 && r.durationMinutes > maxMinutes { return false }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                if !r.name.lowercased().contains(q) && !r.tags.joined().lowercased().contains(q) { return false }
            }
            return true
        }.sorted { a, b in a.isFavorite == b.isFavorite ? a.name < b.name : a.isFavorite }
    }
    var body: some View {
        NavigationStack {
            List {
                Section("筛选") {
                    Picker("分类", selection: $category) { Text("全部").tag(nil as RecipeBoxCategory?); ForEach(RecipeBoxCategory.allCases) { Text($0.rawValue).tag(Optional($0)) } }
                    Picker("难度", selection: $difficulty) { Text("全部").tag(nil as RecipeBoxDifficulty?); ForEach(RecipeBoxDifficulty.allCases) { Text($0.rawValue).tag(Optional($0)) } }
                    Toggle("只看收藏", isOn: $favoritesOnly)
                    Stepper("最长耗时：\(maxMinutes == 0 ? "不限" : "\(maxMinutes) 分钟")", value: $maxMinutes, in: 0...300, step: 15)
                }
                Section("共 \(filtered.count) 道菜谱") {
                    if filtered.isEmpty { Text("没有符合条件的菜谱").foregroundStyle(.secondary) }
                    ForEach(filtered) { r in
                        NavigationLink { RecipeBoxDetailView(recipe: r, store: store) } label: { RecipeBoxRow(recipe: r) }
                        .swipeActions { Button(role: .destructive) { store.deleteRecipe(id: r.id) } label: { Label("删除", systemImage: "trash") } }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "搜索菜名或标签")
            .navigationTitle("菜谱库")
            .toolbar { Button { editing = nil; showEditor = true } label: { Image(systemName: "plus") } }
            .sheet(isPresented: $showEditor) { RecipeBoxEditorView(recipe: editing, store: store) }
        }
    }
}

struct RecipeBoxRow: View {
    let recipe: RecipeBoxRecipe
    var body: some View {
        HStack(spacing: 12) {
            RecipeBoxCover(recipe: recipe).font(.title2).frame(width: 38, height: 38)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                HStack { Text(recipe.name).font(.headline); if recipe.isFavorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow) } }
                Text("\(recipe.category.rawValue) · \(recipe.difficulty.rawValue) · \(recipe.durationMinutes) 分钟 · \(recipe.servings) 人份").font(.caption).foregroundStyle(.secondary)
                if !recipe.tags.isEmpty { Text(recipe.tags.map { "#\($0)" }.joined(separator: " ")).font(.caption2).foregroundStyle(.blue) }
            }
        }.padding(.vertical, 2)
    }
}

// MARK: - 菜谱详情

struct RecipeBoxDetailView: View {
    let recipe: RecipeBoxRecipe
    @ObservedObject var store: RecipeBoxStore
    @State private var showCooking = false
    @State private var showEditor = false
    private var current: RecipeBoxRecipe { store.recipes.first { $0.id == recipe.id } ?? recipe }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    RecipeBoxCover(recipe: current).font(.system(size: 46))
                    VStack(alignment: .leading) {
                        Text(current.name).font(.title2.bold())
                        Text("\(current.category.rawValue) · \(current.difficulty.rawValue) · \(current.durationMinutes) 分钟 · \(current.servings) 人份").font(.caption).foregroundStyle(.secondary)
                        Text("已做过 \(current.cookedCount) 次").font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button { store.toggleFavorite(id: current.id) } label: { Label(current.isFavorite ? "已收藏" : "收藏", systemImage: current.isFavorite ? "star.fill" : "star") }.buttonStyle(.bordered)
                    Button { store.addIngredientsToShopping(from: current) } label: { Label("加入购物清单", systemImage: "cart.badge.plus") }.buttonStyle(.bordered)
                }
                Button { showCooking = true } label: { Label("开始做饭", systemImage: "flame.fill").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                Text("食材清单").font(.headline)
                ForEach(current.ingredients) { i in HStack { Text(i.name); Spacer(); Text("\(i.quantity) \(i.unit)").foregroundStyle(.secondary) }.font(.subheadline) }
                Text("制作步骤").font(.headline)
                ForEach(Array(current.steps.enumerated()), id: \.element.id) { index, s in
                    HStack(alignment: .top) {
                        Text("\(index + 1).").bold()
                        VStack(alignment: .leading) { Text(s.text); if let m = s.timerMinutes, m > 0 { Label("计时 \(m) 分钟", systemImage: "timer").font(.caption).foregroundStyle(.orange) } }
                    }.font(.subheadline)
                }
                if !current.notes.isEmpty { Text("备注").font(.headline); Text(current.notes).font(.subheadline).foregroundStyle(.secondary) }
            }.padding()
        }
        .navigationTitle(current.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("编辑") { showEditor = true } }
        .sheet(isPresented: $showEditor) { RecipeBoxEditorView(recipe: current, store: store) }
        .fullScreenCover(isPresented: $showCooking) { RecipeBoxCookingView(recipe: current, store: store) }
    }
}

// MARK: - 做饭模式：分步引导 + 计时

struct RecipeBoxCookingView: View {
    let recipe: RecipeBoxRecipe
    @ObservedObject var store: RecipeBoxStore
    @Environment(\.dismiss) private var dismiss
    @State private var stepIndex = 0
    @State private var finished: Set<UUID> = []
    @State private var timerEndDate: Date?
    private var steps: [RecipeBoxStep] { recipe.steps }
    private var safeIndex: Int { min(max(0, stepIndex), max(0, steps.count - 1)) }
    private var currentStep: RecipeBoxStep? { steps.indices.contains(safeIndex) ? steps[safeIndex] : nil }
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                HStack(spacing: 8) {
                    ForEach(steps) { s in Circle().fill(finished.contains(s.id) ? Color.green : Color.gray.opacity(0.3)).frame(width: 8, height: 8) }
                }
                if let step = currentStep {
                    Text("第 \(safeIndex + 1) / \(steps.count) 步").font(.caption).foregroundStyle(.secondary)
                    Text(step.text).font(.title3).frame(maxWidth: .infinity, alignment: .leading)
                    if let m = step.timerMinutes, m > 0 { RecipeBoxTimerView(endDate: $timerEndDate, minutes: m) }
                    Spacer()
                    HStack {
                        Button("上一步") { if safeIndex > 0 { stepIndex -= 1; timerEndDate = nil } }.disabled(safeIndex == 0)
                        Spacer()
                        if safeIndex == steps.count - 1 {
                            Button("完成并退出") { finish() }.buttonStyle(.borderedProminent)
                        } else {
                            Button("下一步") { finished.insert(step.id); stepIndex += 1; timerEndDate = nil }.buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    Spacer()
                    Text("这道菜还没有步骤，直接记录一次下厨吧。").foregroundStyle(.secondary)
                    Button("完成") { finish() }.buttonStyle(.borderedProminent)
                    Spacer()
                }
            }.padding(24)
            .navigationTitle("做饭模式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("退出") { dismiss() } }
        }
    }
    private func finish() { store.recordCooked(id: recipe.id); dismiss() }
}

struct RecipeBoxTimerView: View {
    @Binding var endDate: Date?
    let minutes: Int
    var body: some View {
        VStack(spacing: 10) {
            if let end = endDate {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = max(0, Int(end.timeIntervalSince(context.date)))
                    Text("剩余 \(remaining) 秒").font(.title2.monospacedDigit()).foregroundStyle(remaining == 0 ? Color.red : Color.primary)
                }
                Button("停止计时") { endDate = nil }.buttonStyle(.bordered)
            } else {
                Button("开始 \(minutes) 分钟计时") { endDate = Date().addingTimeInterval(Double(minutes * 60)) }.buttonStyle(.bordered)
            }
        }.frame(maxWidth: .infinity).padding().background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
    }
}

// MARK: - 购物清单

struct RecipeBoxShoppingSection: Identifiable {
    let id: RecipeBoxIngredientGroup
    let items: [RecipeBoxShoppingItem]
}

struct RecipeBoxShoppingView: View {
    @ObservedObject var store: RecipeBoxStore
    @State private var showSource = false
    @State private var showClearConfirm = false
    private var grouped: [RecipeBoxShoppingSection] {
        RecipeBoxIngredientGroup.allCases.compactMap { g in
            let items = store.shoppingItems.filter { $0.group == g }
            return items.isEmpty ? nil : RecipeBoxShoppingSection(id: g, items: items)
        }
    }
    var body: some View {
        NavigationStack {
            List {
                if store.shoppingItems.isEmpty { Text("清单为空，点击右上角从菜谱生成食材。").foregroundStyle(.secondary) }
                ForEach(grouped) { section in
                    Section(section.id.rawValue) {
                        ForEach(section.items) { item in
                            HStack(spacing: 10) {
                                Image(systemName: item.isChecked ? "checkmark.square.fill" : "square").foregroundStyle(item.isChecked ? Color.green : Color.secondary)
                                VStack(alignment: .leading) { Text(item.name).strikethrough(item.isChecked); Text("\(item.quantity) \(item.unit)").font(.caption).foregroundStyle(.secondary) }
                                Spacer()
                            }.contentShape(Rectangle()).onTapGesture { store.toggleShoppingItem(id: item.id) }
                        }
                    }
                }
            }
            .navigationTitle("购物清单")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("清空") { showClearConfirm = true } }
                ToolbarItem(placement: .topBarTrailing) { Button { showSource = true } label: { Image(systemName: "plus") } }
            }
            .sheet(isPresented: $showSource) { RecipeBoxShoppingSourceView(store: store) }
            .alert("清空购物清单？", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) { store.clearShoppingList() }
            }
        }
    }
}

struct RecipeBoxShoppingSourceView: View {
    @ObservedObject var store: RecipeBoxStore
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<UUID> = []
    var body: some View {
        NavigationStack {
            List {
                ForEach(store.recipes) { r in
                    HStack(spacing: 10) {
                        Image(systemName: selected.contains(r.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(selected.contains(r.id) ? Color.blue : Color.secondary)
                        VStack(alignment: .leading) { Text(r.name); Text("\(r.ingredients.count) 种食材").font(.caption).foregroundStyle(.secondary) }
                    }.contentShape(Rectangle()).onTapGesture {
                        if selected.contains(r.id) { selected.remove(r.id) } else { selected.insert(r.id) }
                    }
                }
            }
            .navigationTitle("选择菜谱")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("生成") { store.generateShoppingList(from: store.recipes.filter { selected.contains($0.id) }); dismiss() } }
            }
        }
    }
}

// MARK: - 今天吃什么：随机推荐

struct RecipeBoxRandomView: View {
    @ObservedObject var store: RecipeBoxStore
    @State private var category: RecipeBoxCategory?
    @State private var maxMinutes = 0
    @State private var picked: RecipeBoxRecipe?
    private var candidates: [RecipeBoxRecipe] {
        store.recipes.filter { r in
            if let c = category, r.category != c { return false }
            if maxMinutes > 0 && r.durationMinutes > maxMinutes { return false }
            return true
        }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Picker("分类", selection: $category) { Text("全部").tag(nil as RecipeBoxCategory?); ForEach(RecipeBoxCategory.allCases) { Text($0.rawValue).tag(Optional($0)) } }
                    Stepper("最长耗时：\(maxMinutes == 0 ? "不限" : "\(maxMinutes) 分钟")", value: $maxMinutes, in: 0...300, step: 15)
                    Button { picked = candidates.randomElement() } label: { Label("今天吃什么？", systemImage: "dice.fill").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).disabled(candidates.isEmpty)
                    if let picked = picked {
                        VStack(spacing: 10) {
                            RecipeBoxCover(recipe: picked).font(.system(size: 56))
                            Text(picked.name).font(.title.bold())
                            Text("\(picked.category.rawValue) · \(picked.durationMinutes) 分钟 · \(picked.difficulty.rawValue)").font(.subheadline).foregroundStyle(.secondary)
                            NavigationLink("查看菜谱详情") { RecipeBoxDetailView(recipe: picked, store: store) }.buttonStyle(.bordered)
                        }.frame(maxWidth: .infinity).padding().background(RoundedRectangle(cornerRadius: 16).fill(Color.secondary.opacity(0.08)))
                    } else {
                        Text("当前条件下有 \(candidates.count) 道菜可选").font(.subheadline).foregroundStyle(.secondary)
                    }
                }.padding()
            }.navigationTitle("今天吃什么")
        }
    }
}

// MARK: - 统计 + JSON 导入导出

struct RecipeBoxStatsView: View {
    @ObservedObject var store: RecipeBoxStore
    @State private var showExport = false
    @State private var showImport = false
    @State private var importText = ""
    @State private var status = ""
    private var exportText: String {
        guard let data = try? store.exportJSON(), let text = String(data: data, encoding: .utf8) else { return "导出失败" }
        return text
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) { card("菜谱总数", "\(store.totalRecipes)"); card("累计下厨", "\(store.totalCooked)") }
                    Text("最近常做").font(.headline)
                    if store.mostCooked.isEmpty { Text("还没有下厨记录").font(.subheadline).foregroundStyle(.secondary) }
                    ForEach(Array(store.mostCooked.prefix(5))) { r in HStack { Text(r.name); Spacer(); Text("\(r.cookedCount) 次").foregroundStyle(.secondary) }.font(.subheadline) }
                    Text("最近制作").font(.headline)
                    if store.recentlyCooked.isEmpty { Text("还没有制作日期").font(.subheadline).foregroundStyle(.secondary) }
                    ForEach(Array(store.recentlyCooked.prefix(5))) { r in HStack { Text(r.name); Spacer(); Text(r.lastCookedDate?.formatted(date: .abbreviated, time: .omitted) ?? "").font(.caption).foregroundStyle(.secondary) }.font(.subheadline) }
                    HStack(spacing: 12) { Button("导出 JSON") { showExport = true }.buttonStyle(.bordered); Button("导入 JSON") { showImport = true }.buttonStyle(.bordered) }
                    if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary) }
                }.padding()
            }
            .navigationTitle("统计")
            .sheet(isPresented: $showExport) { RecipeBoxTextSheet(title: "导出数据", text: exportText) }
            .sheet(isPresented: $showImport) {
                NavigationStack {
                    VStack(spacing: 12) {
                        TextEditor(text: $importText).frame(minHeight: 220).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.4)))
                        Button("导入并覆盖") {
                            do { try store.importJSON(Data(importText.utf8)); status = "导入成功"; showImport = false }
                            catch { status = "导入失败：\(error.localizedDescription)" }
                        }.buttonStyle(.borderedProminent)
                    }.padding().navigationTitle("导入 JSON")
                    .toolbar { Button("关闭") { showImport = false } }
                }
            }
        }
    }
    @ViewBuilder
    private func card(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) { Text(value).font(.title.bold()); Text(title).font(.caption).foregroundStyle(.secondary) }
            .frame(maxWidth: .infinity).padding().background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.1)))
    }
}

struct RecipeBoxTextSheet: View {
    let title: String
    let text: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView { Text(text).font(.footnote.monospaced()).textSelection(.enabled).padding() }
                .navigationTitle(title).toolbar { Button("关闭") { dismiss() } }
        }
    }
}

// MARK: - 新建 / 编辑菜谱

struct RecipeBoxEditorView: View {
    @ObservedObject var store: RecipeBoxStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: RecipeBoxRecipe
    @State private var tags = ""
    private let isNew: Bool
    init(recipe: RecipeBoxRecipe?, store: RecipeBoxStore) {
        self.store = store
        isNew = recipe == nil
        _draft = State(initialValue: recipe ?? RecipeBoxRecipe(name: ""))
        _tags = State(initialValue: recipe?.tags.joined(separator: ",") ?? "")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("菜名", text: $draft.name)
                    Picker("分类", selection: $draft.category) { ForEach(RecipeBoxCategory.allCases) { Text($0.rawValue).tag($0) } }
                    Picker("难度", selection: $draft.difficulty) { ForEach(RecipeBoxDifficulty.allCases) { Text($0.rawValue).tag($0) } }
                    Stepper("耗时 \(draft.durationMinutes) 分钟", value: $draft.durationMinutes, in: 5...480, step: 5)
                    Stepper("份量 \(draft.servings) 人份", value: $draft.servings, in: 1...20)
                    TextField("封面 emoji 或 SF Symbol 名", text: $draft.cover)
                    Toggle("封面使用 SF Symbol", isOn: $draft.usesSymbol)
                    TextField("标签（逗号分隔）", text: $tags)
                }
                Section("食材清单") {
                    ForEach($draft.ingredients) { $i in
                        HStack { TextField("名称", text: $i.name); TextField("用量", text: $i.quantity).frame(width: 60); TextField("单位", text: $i.unit).frame(width: 45) }
                        Picker("类别", selection: $i.group) { ForEach(RecipeBoxIngredientGroup.allCases) { Text($0.rawValue).tag($0) } }
                    }
                    Button("添加食材") { draft.ingredients.append(RecipeBoxIngredient(name: "", quantity: "", unit: "", group: .other)) }
                }
                Section("制作步骤") {
                    ForEach($draft.steps) { $s in
                        TextField("步骤描述", text: $s.text)
                        Stepper("计时 \(s.timerMinutes ?? 0) 分钟", value: Binding(get: { s.timerMinutes ?? 0 }, set: { s.timerMinutes = $0 }), in: 0...120)
                    }
                    Button("添加步骤") { draft.steps.append(RecipeBoxStep(text: "")) }
                }
                Section("备注") { TextEditor(text: $draft.notes).frame(minHeight: 70) }
            }
            .navigationTitle(isNew ? "新建菜谱" : "编辑菜谱")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { save() } }
            }
        }
    }
    private func save() {
        var r = draft
        r.tags = tags.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if isNew { store.addRecipe(r) } else { store.updateRecipe(r) }
        dismiss()
    }
}
