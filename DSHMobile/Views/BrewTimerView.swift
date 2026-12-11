import Foundation
import SwiftUI

private func brewTime(_ seconds: Int) -> String {
    let value = max(0, seconds)
    return String(format: "%02d:%02d", value / 60, value % 60)
}

private func brewDate(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    return formatter.string(from: date)
}

// MARK: - 根视图
struct BrewTimerView: View {
    @StateObject private var store: BrewTimerStore
    @State private var tab: Int = 0
    @MainActor
    init() { _store = StateObject(wrappedValue: BrewTimerStore()) }

    var body: some View {
        TabView(selection: $tab) {
            BrewTimerBrewScreen(store: store).tag(0).tabItem { Label("冲煮", systemImage: "cup.and.saucer.fill") }
            BrewTimerRatioScreen(store: store).tag(1).tabItem { Label("粉水比", systemImage: "scale.3d") }
            BrewTimerHistoryScreen(store: store).tag(2).tabItem { Label("日志", systemImage: "book.closed.fill") }
        }
        .environmentObject(store)
        .preferredColorScheme(.dark)
    }
}

// MARK: - 自绘双层进度环
struct BrewTimerRing: View {
    let progress: Double
    let stageProgress: Double
    let remaining: Int
    let title: String
    var body: some View {
        ZStack {
            Circle().stroke(BrewTimerTheme.track, lineWidth: 16)
            Circle().trim(from: 0, to: CGFloat(progress)).stroke(BrewTimerTheme.crema, style: StrokeStyle(lineWidth: 16, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.linear(duration: 0.12), value: progress)
            Circle().trim(from: 0, to: CGFloat(stageProgress)).stroke(BrewTimerTheme.mint, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.linear(duration: 0.12), value: stageProgress)
            VStack(spacing: 6) {
                Text(title).font(.caption).foregroundStyle(BrewTimerTheme.inkSoft)
                Text(brewTime(remaining)).font(.system(size: 46, weight: .semibold, design: .monospaced)).foregroundStyle(BrewTimerTheme.ink)
                Text("总用时剩余").font(.caption2).foregroundStyle(BrewTimerTheme.inkSoft)
            }
        }.frame(height: 280)
    }
}

// MARK: - 冲煮主界面
struct BrewTimerBrewScreen: View {
    @ObservedObject var store: BrewTimerStore
    @State private var showPlanPicker = false
    @State private var showEditor = false
    @State private var showSave = false
    private var plan: BrewTimerPlan { store.selectedPlan }
    private var stageTitle: String {
        if store.status == .finished { return "冲煮完成" }
        guard let current = store.currentStage else { return "等待开始" }
        return "\(current.note) · 下一节点 \(store.stageRemaining)s"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                BrewTimerTheme.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        planCard
                        BrewTimerRing(progress: store.progress, stageProgress: store.stageProgress, remaining: store.remainingTotal, title: stageTitle)
                        stageCard
                        controlRow
                    }.padding(16)
                }
            }
            .navigationTitle("手冲计时")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        Button { showEditor = true } label: { Image(systemName: "slider.horizontal.3") }
                        Button { showPlanPicker = true } label: { Image(systemName: "square.stack.3d.up") }
                    }
                }
            }
            .sheet(isPresented: $showPlanPicker) { BrewTimerPlanPicker(store: store) }
            .sheet(isPresented: $showEditor) {
                if store.selectedPlan.isCustom {
                    BrewTimerPlanEditor(plan: Binding(get: { store.selectedPlan }, set: { store.updatePlan($0) }), store: store)
                } else {
                    BrewTimerPlanInfo(plan: plan, store: store)
                }
            }
            .sheet(isPresented: $showSave) { BrewTimerSaveSheet(store: store) }
        }
    }

    private var planCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading) {
                    Text(plan.name).font(.title2.bold()).foregroundStyle(BrewTimerTheme.ink)
                    Text(plan.isCustom ? "自定义方案" : "内置推荐方案").font(.caption).foregroundStyle(BrewTimerTheme.inkSoft)
                }
                Spacer()
                Button("切换方案") { showPlanPicker = true }.buttonStyle(.bordered).tint(BrewTimerTheme.crema)
            }
            HStack(spacing: 0) {
                param("粉量", "\(String(format: "%.1f", plan.coffee))g")
                param("水量", "\(plan.water)g")
                param("水温", "\(plan.temperature)℃")
                param("总时长", brewTime(plan.duration))
            }
        }.padding(16).background(BrewTimerTheme.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    private func param(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.headline).foregroundStyle(BrewTimerTheme.crema)
            Text(title).font(.caption2).foregroundStyle(BrewTimerTheme.inkSoft)
        }.frame(maxWidth: .infinity)
    }

    private var stageCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("注水阶段").font(.headline).foregroundStyle(BrewTimerTheme.ink)
                Spacer()
                Text("已用 \(brewTime(Int(store.elapsed)))").font(.caption).foregroundStyle(BrewTimerTheme.inkSoft)
            }
            if plan.stages.isEmpty {
                Text("还没有阶段，点右上角编辑按钮添加。").font(.caption).foregroundStyle(BrewTimerTheme.inkSoft)
            } else {
                ForEach(plan.stages.indices, id: \.self) { index in
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().fill(index == store.currentStageIndex ? BrewTimerTheme.crema : BrewTimerTheme.surfaceLight)
                            Text("\(index + 1)").font(.caption.bold()).foregroundStyle(index == store.currentStageIndex ? BrewTimerTheme.canvas : BrewTimerTheme.inkSoft)
                        }.frame(width: 26, height: 26)
                        VStack(alignment: .leading) {
                            Text(plan.stages[index].note).font(.subheadline).foregroundStyle(index <= store.currentStageIndex ? BrewTimerTheme.ink : BrewTimerTheme.inkSoft)
                            Text("\(brewTime(plan.stages[index].time)) · 累计 \(plan.stages[index].water)g").font(.caption2).foregroundStyle(BrewTimerTheme.inkSoft)
                        }
                        Spacer()
                        if index == store.currentStageIndex { Image(systemName: "waveform.path.ecg").foregroundStyle(BrewTimerTheme.mint) }
                    }.padding(.vertical, 4)
                }
            }
        }.padding(16).background(BrewTimerTheme.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    private var controlRow: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    if store.status == .running { store.pause() } else { store.start() }
                } label: {
                    Label(store.status == .running ? "暂停" : (store.status == .paused ? "继续" : "开始"), systemImage: store.status == .running ? "pause.fill" : "play.fill").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).tint(BrewTimerTheme.crema)
                Button { store.resetTimer() } label: { Label("重置", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity) }.buttonStyle(.bordered).tint(BrewTimerTheme.inkSoft)
                Button { store.skipStage() } label: { Label("跳过", systemImage: "forward.fill").frame(maxWidth: .infinity) }.buttonStyle(.bordered).tint(BrewTimerTheme.mint)
            }
            Button { showSave = true } label: { Label("记录本次冲煮", systemImage: "square.and.pencil").frame(maxWidth: .infinity) }.buttonStyle(.bordered).tint(BrewTimerTheme.cremaDim)
        }
    }
}

// MARK: - 粉水比计算器
struct BrewTimerRatioScreen: View {
    @ObservedObject var store: BrewTimerStore
    @State private var mode: Int = 0
    @State private var coffeeText: String = "15"
    @State private var waterText: String = "240"
    private var ratioValue: Double { store.ratio.rawValue }
    private var derivedWater: Int { Int(((Double(coffeeText) ?? 0) * ratioValue).rounded()) }
    private var derivedCoffee: Double { (Double(waterText) ?? 0) / ratioValue }

    var body: some View {
        NavigationStack {
            ZStack {
                BrewTimerTheme.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("快捷比例").font(.headline).foregroundStyle(BrewTimerTheme.ink)
                            HStack(spacing: 10) {
                                ForEach(BrewTimerRatio.allCases) { item in
                                    Button { store.setRatio(item) } label: { Text(item.label).font(.headline).frame(maxWidth: .infinity) }
                                        .buttonStyle(.borderedProminent).tint(item == store.ratio ? BrewTimerTheme.crema : BrewTimerTheme.surfaceLight)
                                }
                            }
                        }.padding(16).background(BrewTimerTheme.surface, in: RoundedRectangle(cornerRadius: 18))

                        Picker("计算方向", selection: $mode) {
                            Text("由粉算水").tag(0)
                            Text("由水算粉").tag(1)
                        }.pickerStyle(.segmented)

                        VStack(alignment: .leading, spacing: 10) {
                            Text(mode == 0 ? "输入粉量" : "输入水量").font(.headline).foregroundStyle(BrewTimerTheme.ink)
                            if mode == 0 {
                                TextField("粉量 (g)", text: $coffeeText).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                            } else {
                                TextField("水量 (g)", text: $waterText).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                            }
                            VStack(spacing: 4) {
                                Text(mode == 0 ? "建议水量" : "建议粉量").font(.caption).foregroundStyle(BrewTimerTheme.inkSoft)
                                Text(mode == 0 ? "\(derivedWater) g" : String(format: "%.1f g", derivedCoffee)).font(.largeTitle.bold()).foregroundStyle(BrewTimerTheme.crema)
                                Text("按 \(store.ratio.label) 计算").font(.caption2).foregroundStyle(BrewTimerTheme.inkSoft)
                            }.frame(maxWidth: .infinity).padding(.top, 8)
                        }.padding(16).background(BrewTimerTheme.surface, in: RoundedRectangle(cornerRadius: 18))

                        Button { store.applyRatioToPlan() } label: { Label("应用到当前方案（\(store.selectedPlan.name)）", systemImage: "checkmark.circle").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).tint(BrewTimerTheme.crema)
                        Text("1:15 偏浓郁，1:16 均衡，1:17 偏清爽。可按豆子烘焙度微调。").font(.caption).foregroundStyle(BrewTimerTheme.inkSoft).frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(16)
                }
            }.navigationTitle("粉水比")
        }
    }
}

// MARK: - 冲煮日志
struct BrewTimerHistoryScreen: View {
    @ObservedObject var store: BrewTimerStore
    var body: some View {
        NavigationStack {
            List {
                Section("本月概览") {
                    HStack(spacing: 12) {
                        stat("冲煮次数", "\(store.monthRecordCount)")
                        stat("平均评分", String(format: "%.1f", store.monthAverageRating))
                    }
                }
                Section("冲煮记录") {
                    if store.records.isEmpty {
                        BrewTimerEmptyState(symbol: "cup.and.saucer", title: "还没有冲煮记录", message: "完成一杯手冲后，回到「冲煮」页点击“记录本次冲煮”，即可保存粉量、水量、时长与评分。")
                    } else {
                        ForEach(store.records) { record in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(record.planName).font(.headline).foregroundStyle(BrewTimerTheme.ink)
                                    Spacer()
                                    Text(brewDate(record.date)).font(.caption2).foregroundStyle(BrewTimerTheme.inkSoft)
                                }
                                HStack(spacing: 10) {
                                    Label("\(String(format: "%.1f", record.coffee))g", systemImage: "scalemass")
                                    Label("\(record.water)g", systemImage: "drop")
                                    Label(brewTime(record.actualDuration), systemImage: "timer")
                                }.font(.caption).foregroundStyle(BrewTimerTheme.inkSoft)
                                HStack(spacing: 2) {
                                    ForEach(1...5, id: \.self) { i in
                                        Image(systemName: i <= record.rating ? "star.fill" : "star").font(.caption).foregroundStyle(i <= record.rating ? BrewTimerTheme.crema : BrewTimerTheme.track)
                                    }
                                    if !record.note.isEmpty { Text(record.note).font(.caption2).foregroundStyle(BrewTimerTheme.inkSoft).lineLimit(1) }
                                }
                            }.padding(.vertical, 4)
                        }.onDelete { offsets in
                            if let first = offsets.first { store.deleteRecord(store.records[first].id) }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped).scrollContentBackground(.hidden).background(BrewTimerTheme.canvas)
            .navigationTitle("冲煮日志")
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title2.bold()).foregroundStyle(BrewTimerTheme.crema)
            Text(title).font(.caption).foregroundStyle(BrewTimerTheme.inkSoft)
        }.frame(maxWidth: .infinity)
    }
}

struct BrewTimerEmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 38)).foregroundStyle(BrewTimerTheme.cremaDim)
            Text(title).font(.headline).foregroundStyle(BrewTimerTheme.ink)
            Text(message).font(.caption).foregroundStyle(BrewTimerTheme.inkSoft).multilineTextAlignment(.center)
        }.padding(24)
    }
}

// MARK: - 方案选择
struct BrewTimerPlanPicker: View {
    @ObservedObject var store: BrewTimerStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("内置与自定义方案") {
                    ForEach(store.plans) { plan in
                        Button {
                            store.selectPlan(plan.id)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(plan.name).foregroundStyle(BrewTimerTheme.ink)
                                    Text("\(String(format: "%.1f", plan.coffee))g 粉 · \(plan.water)g 水 · \(brewTime(plan.duration))").font(.caption).foregroundStyle(BrewTimerTheme.inkSoft)
                                }
                                Spacer()
                                if plan.id == store.selectedPlanID { Image(systemName: "checkmark").foregroundStyle(BrewTimerTheme.crema) }
                            }
                        }
                    }
                }
                Section {
                    Button { store.createCustomPlan(); dismiss() } label: { Label("新建自定义方案", systemImage: "plus.circle.fill") }
                }
            }.navigationTitle("选择冲煮方案").toolbar { Button("完成") { dismiss() } }
        }
    }
}

// MARK: - 内置方案详情（只读，可复制编辑）
struct BrewTimerPlanInfo: View {
    let plan: BrewTimerPlan
    @ObservedObject var store: BrewTimerStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("参数") {
                    LabeledContent("粉量", value: "\(String(format: "%.1f", plan.coffee)) g")
                    LabeledContent("水量", value: "\(plan.water) g")
                    LabeledContent("水温", value: "\(plan.temperature) ℃")
                    LabeledContent("总时长", value: brewTime(plan.duration))
                }
                Section("注水阶段") {
                    ForEach(plan.stages) { stage in
                        HStack {
                            Text(brewTime(stage.time)).foregroundStyle(BrewTimerTheme.crema)
                            Text(stage.note)
                            Spacer()
                            Text("\(stage.water)g").foregroundStyle(BrewTimerTheme.inkSoft)
                        }
                    }
                }
                Section {
                    Button {
                        store.createCustomPlan()
                        var copy = store.selectedPlan
                        copy.name = plan.name + " 副本"
                        copy.coffee = plan.coffee
                        copy.water = plan.water
                        copy.temperature = plan.temperature
                        copy.duration = plan.duration
                        copy.stages = plan.stages
                        store.updatePlan(copy)
                        dismiss()
                    } label: { Label("复制为自定义方案后可编辑", systemImage: "doc.badge.plus") }
                }
            }.navigationTitle(plan.name).toolbar { Button("完成") { dismiss() } }
        }
    }
}

// MARK: - 自定义方案编辑（增删改阶段）
struct BrewTimerPlanEditor: View {
    @Binding var plan: BrewTimerPlan
    @ObservedObject var store: BrewTimerStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("方案名称") { TextField("名称", text: $plan.name) }
                Section("基础参数") {
                    Stepper("粉量 \(String(format: "%.1f", plan.coffee)) g", value: $plan.coffee, in: 5...60, step: 0.5)
                    Stepper("水量 \(plan.water) g", value: $plan.water, in: 50...1000, step: 10)
                    Stepper("水温 \(plan.temperature) ℃", value: $plan.temperature, in: 70...100)
                    Stepper("总时长 \(brewTime(plan.duration))", value: $plan.duration, in: 30...600, step: 5)
                }
                Section("注水阶段") {
                    ForEach(plan.stages.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("第 \(index + 1) 阶段").font(.subheadline.bold())
                                Spacer()
                                Button(role: .destructive) { plan.stages.remove(at: index) } label: { Image(systemName: "trash") }
                            }
                            Stepper("时间 \(brewTime(plan.stages[index].time))", value: $plan.stages[index].time, in: 0...900, step: 5)
                            Stepper("累计水量 \(plan.stages[index].water) g", value: $plan.stages[index].water, in: 0...1000, step: 10)
                            TextField("阶段提示", text: $plan.stages[index].note).textFieldStyle(.roundedBorder)
                        }.padding(.vertical, 4)
                    }
                    Button {
                        let last = plan.stages.last?.time ?? 0
                        plan.stages.append(BrewTimerStage(time: min(last + 30, plan.duration), water: plan.water, note: "新注水节点"))
                    } label: { Label("添加阶段", systemImage: "plus.circle") }
                }
                if plan.isCustom {
                    Section {
                        Button(role: .destructive) { store.deletePlan(plan.id); dismiss() } label: { Label("删除此方案", systemImage: "trash") }
                    }
                }
            }.navigationTitle("编辑方案").toolbar { Button("完成") { dismiss() } }
        }
    }
}

// MARK: - 保存冲煮记录
struct BrewTimerSaveSheet: View {
    @ObservedObject var store: BrewTimerStore
    @Environment(\.dismiss) private var dismiss
    @State private var rating: Int = 4
    @State private var note: String = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("本次冲煮") {
                    LabeledContent("方案", value: store.selectedPlan.name)
                    LabeledContent("粉量", value: "\(String(format: "%.1f", store.selectedPlan.coffee)) g")
                    LabeledContent("水量", value: "\(store.selectedPlan.water) g")
                    LabeledContent("实际用时", value: brewTime(Int(store.elapsed.rounded())))
                }
                Section("评分") {
                    HStack(spacing: 12) {
                        ForEach(1...5, id: \.self) { value in
                            Button { rating = value } label: {
                                Image(systemName: value <= rating ? "star.fill" : "star").font(.title2).foregroundStyle(value <= rating ? BrewTimerTheme.crema : BrewTimerTheme.track)
                            }
                        }
                    }
                }
                Section("备注") { TextEditor(text: $note).frame(minHeight: 80) }
            }
            .navigationTitle("记录本次")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.addRecord(coffee: store.selectedPlan.coffee, water: store.selectedPlan.water, actualDuration: Int(store.elapsed.rounded()), rating: rating, note: note)
                        dismiss()
                    }
                }
            }
        }
    }
}
