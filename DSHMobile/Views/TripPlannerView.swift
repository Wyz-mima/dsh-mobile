import SwiftUI
import Foundation
import UIKit

/// 多日行程规划界面：行程时间线 → 打包清单 → 预算汇总 → 行程卡片导出。
/// 纯 SwiftUI + Foundation + UIKit（仅用于复制到剪贴板），无第三方依赖，无需构造参数。
struct TripPlannerView: View {
    @StateObject private var core = TripPlannerCore.shared

    // MARK: 页面状态
    @State private var tab: Int = 0

    // 行程编辑
    @State private var showTripEditor = false
    @State private var editingTripID: UUID?
    @State private var tripTitle = ""
    @State private var tripDestination = ""
    @State private var tripStartDate = Date()
    @State private var tripEndDate = Date()
    @State private var tripBudget: Double = 5000
    @State private var tripNote = ""

    // 活动编辑
    @State private var showActivityEditor = false
    @State private var editingActivityID: UUID?
    @State private var editDayID: UUID?
    @State private var actTitle = ""
    @State private var actLocation = ""
    @State private var actTime = Date()
    @State private var actDuration = 60
    @State private var actCost: Double = 0
    @State private var actCategory: TripPlannerActivityCategory = .sight
    @State private var actNote = ""

    // 每日主题编辑
    @State private var showThemeEditor = false
    @State private var themeDayID: UUID?
    @State private var themeText = ""

    // 打包清单
    @State private var packingName = ""
    @State private var packingCategory: TripPlannerPackingCategory = .other
    @State private var packingFilter: TripPlannerPackingCategory?

    // 删除确认
    @State private var showDeleteTripConfirm = false
    @State private var tripToDeleteID: UUID?

    // MARK: Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("模式", selection: $tab) {
                    Text("行程").tag(0)
                    Text("清单").tag(1)
                    Text("预算").tag(2)
                    Text("卡片").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                Group {
                    if tab == 0 {
                        itineraryView
                    } else if tab == 1 {
                        packingView
                    } else if tab == 2 {
                        budgetView
                    } else {
                        cardView
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("多日行程规划")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showTripEditor) { tripEditorSheet }
            .sheet(isPresented: $showActivityEditor) { activityEditorSheet }
            .sheet(isPresented: $showThemeEditor) { themeEditorSheet }
            .alert("删除行程？", isPresented: $showDeleteTripConfirm) {
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    if let id = tripToDeleteID {
                        core.deleteTrip(id: id)
                    }
                }
            } message: {
                Text("删除后无法恢复，其他行程不受影响。")
            }
        }
    }

    // MARK: 工具栏

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Menu {
                ForEach(core.trips) { trip in
                    Button {
                        core.selectTrip(id: trip.id)
                    } label: {
                        HStack {
                            Text(trip.title)
                            if trip.id == core.activeTripID {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
                Divider()
                Button {
                    openTripEditorForNew()
                } label: {
                    Label("新建行程", systemImage: "plus")
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "suitcase")
                    Text(core.currentTrip?.title ?? "选择行程")
                        .lineLimit(1)
                }
            }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            HStack(spacing: 12) {
                Button {
                    core.loadSample()
                } label: {
                    Image(systemName: "sparkles")
                }
                Button {
                    openTripEditorForNew()
                } label: {
                    Image(systemName: "plus.circle")
                }
                if core.hasTrip {
                    Menu {
                        Button {
                            if let id = core.activeTripID {
                                core.toggleTripFavorite(id: id)
                            }
                        } label: {
                            Label(core.currentTrip?.isFavorite == true ? "取消收藏" : "收藏行程", systemImage: "star")
                        }
                        Button {
                            openTripEditorForEdit()
                        } label: {
                            Label("编辑行程信息", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            tripToDeleteID = core.activeTripID
                            showDeleteTripConfirm = true
                        } label: {
                            Label("删除当前行程", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
    }

    // MARK: 行程页

    private var itineraryView: some View {
        Group {
            if core.hasTrip {
                ScrollView {
                    VStack(spacing: 16) {
                        tripHeaderCard
                        Text(core.statusMessage)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if !core.conflicts.isEmpty {
                            Button {
                                tab = 2
                            } label: {
                                HStack {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundColor(.orange)
                                    Text("\(core.conflicts.count) 处行程提示，点此查看")
                                        .font(.subheadline)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .padding(12)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }

                        ForEach(core.daySections) { day in
                            dayCard(day)
                        }

                        Button {
                            core.addDay()
                        } label: {
                            HStack {
                                Image(systemName: "plus.circle")
                                Text("添加一天")
                            }
                            .font(.subheadline)
                            .frame(maxWidth: .infinity)
                            .padding(14)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 24)
                    }
                    .padding(16)
                }
            } else {
                emptyState
            }
        }
    }

    private var tripHeaderCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(core.currentTrip?.title ?? "")
                    .font(.title2.bold())
                    .foregroundColor(.primary)
                Spacer()
                if let trip = core.currentTrip {
                    Image(systemName: trip.favoriteSymbol)
                        .foregroundColor(.yellow)
                }
            }
            Text("\(core.currentTrip?.destinationText ?? "") · \(core.currentTrip?.dateRangeText ?? "")")
                .font(.subheadline)
                .foregroundColor(.secondary)
            HStack(spacing: 12) {
                statCell(title: "天数", value: "\(core.activeDayCount)")
                statCell(title: "活动", value: "\(core.activeActivityCount)")
                statCell(title: "花费", value: core.totalCostText)
                statCell(title: "打包", value: "\(core.packingProgressPercent)%")
            }
            if let note = core.currentTrip?.note, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color.blue.opacity(0.18), Color.purple.opacity(0.12)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 16)
        )
    }

    @ViewBuilder
    private func dayCard(_ day: TripPlannerDay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("第 \(day.dayIndex) 天 · \(day.dateText)")
                        .font(.headline)
                    Text(day.themeText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    openThemeEditor(day)
                } label: {
                    Image(systemName: "pencil.circle")
                        .foregroundColor(.blue)
                }
                Button {
                    core.removeDay(id: day.id)
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(.red)
                }
            }
            Divider()
            if core.timeline(for: day.id).isEmpty {
                Text("暂无活动，点下方按钮添加")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(core.timeline(for: day.id)) { activity in
                    activityRow(activity, dayID: day.id)
                }
            }
            HStack {
                Button {
                    openActivityEditor(for: day.id)
                } label: {
                    Label("添加活动", systemImage: "plus")
                        .font(.subheadline)
                }
                Spacer()
                Text("当日 \(day.costText)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func activityRow(_ activity: TripPlannerActivity, dayID: UUID) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 2) {
                Text(activity.startTimeText)
                    .font(.caption.bold())
                    .foregroundColor(.blue)
                Text(activity.endTimeText)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .frame(width: 48)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Image(systemName: activity.category.symbol)
                        .foregroundColor(.blue)
                        .frame(width: 18)
                    Text(activity.title)
                        .font(.subheadline.bold())
                        .foregroundColor(.primary)
                    Spacer()
                    Text(activity.costText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Text(activity.locationText)
                    .font(.caption)
                    .foregroundColor(.secondary)
                if !activity.note.isEmpty {
                    Text(activity.note)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
                Text("\(activity.durationText) · \(activity.category.rawValue)")
                    .font(.caption2)
                    .foregroundColor(.teal)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            openActivityEditor(dayID: dayID, activity: activity)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                core.removeActivity(dayID: dayID, id: activity.id)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    // MARK: 打包清单页

    private var packingView: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                TextField("添加打包物品…", text: $packingName)
                    .textFieldStyle(.roundedBorder)
                Menu {
                    ForEach(TripPlannerPackingCategory.allCases) { category in
                        Button {
                            packingCategory = category
                        } label: {
                            Label(category.rawValue, systemImage: category.symbol)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(packingCategory.rawValue)
                        Image(systemName: "chevron.down")
                    }
                    .font(.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                }
                Button {
                    addPackingItem()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundColor(.blue)
                }
                .disabled(packingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 16)

            HStack {
                Menu {
                    Button {
                        packingFilter = nil
                    } label: {
                        Text("全部分类")
                    }
                    ForEach(TripPlannerPackingCategory.allCases) { category in
                        Button {
                            packingFilter = category
                        } label: {
                            Label(category.rawValue, systemImage: category.symbol)
                        }
                    }
                } label: {
                    Label(packingFilter?.rawValue ?? "全部分类", systemImage: "line.3.horizontal.decrease.circle")
                        .font(.subheadline)
                }
                Spacer()
                Button {
                    core.applyPackingTemplate()
                } label: {
                    Text("必备模板").font(.subheadline)
                }
                Button {
                    core.clearCheckedPacking()
                } label: {
                    Text("清除已勾").font(.subheadline)
                }
            }
            .padding(.horizontal, 16)

            VStack(spacing: 4) {
                ProgressView(value: core.packingProgress)
                    .tint(.green)
                Text("已打包 \(core.currentTrip?.packedCount ?? 0) / \(core.currentTrip?.packingTotal ?? 0) 项（\(core.packingProgressPercent)%）")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)

            if core.hasTrip {
                List {
                    ForEach(filteredPacking) { item in
                        packingRow(item)
                    }
                }
                .listStyle(.insetGrouped)
            } else {
                emptyState
            }
        }
    }

    private var filteredPacking: [TripPlannerPackingItem] {
        guard let packing = core.currentTrip?.packing else { return [] }
        if let filter = packingFilter {
            return packing.filter { $0.category == filter }
        }
        return packing
    }

    @ViewBuilder
    private func packingRow(_ item: TripPlannerPackingItem) -> some View {
        HStack(spacing: 10) {
            Button {
                core.togglePackingItem(id: item.id)
            } label: {
                Image(systemName: item.isChecked ? "checkmark.square.fill" : "square")
                    .foregroundColor(item.isChecked ? .green : .secondary)
                    .font(.title3)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .strikethrough(item.isChecked)
                    .foregroundColor(item.isChecked ? .secondary : .primary)
                Text(item.category.rawValue)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Stepper(value: Binding(
                get: { item.quantity },
                set: { core.setPackingQuantity(id: item.id, quantity: $0) }
            ), in: 1...99) {
                Text(item.quantityText)
            }
                .labelsHidden()
                .frame(width: 56)
            Text(item.quantityText)
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(width: 26, alignment: .trailing)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                core.removePackingItem(id: item.id)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    // MARK: 预算页

    private var budgetView: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    budgetTile(title: "总预算", value: core.budgetLimitText, color: .blue)
                    budgetTile(title: "已花费", value: core.totalCostText, color: .purple)
                }
                HStack(spacing: 12) {
                    budgetTile(
                        title: core.isOverBudget ? "超出预算" : "剩余预算",
                        value: core.remainingText,
                        color: core.isOverBudget ? .red : .green
                    )
                    budgetTile(title: "日均花费", value: TripPlannerFormat.money(core.averageDailyCost), color: .orange)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("预算使用 \(core.expensePercent)%")
                        .font(.headline)
                    ProgressView(value: core.expenseRatio)
                        .tint(core.isOverBudget ? .red : .blue)
                    if core.isOverBudget {
                        Text("已超出预算，请调整活动花费或提高预算上限。")
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 10) {
                    Text("每日花费")
                        .font(.headline)
                    ForEach(core.daySections) { day in
                        HStack(spacing: 8) {
                            Text("D\(day.dayIndex)")
                                .font(.caption)
                                .frame(width: 28, alignment: .leading)
                            ProgressView(value: core.dayCostRatio(day.id))
                                .tint(.teal)
                            Text(day.costText)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(width: 70, alignment: .trailing)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 10) {
                    Text("分类占比")
                        .font(.headline)
                    ForEach(core.categoryTotals()) { total in
                        HStack(spacing: 8) {
                            Image(systemName: total.symbol)
                                .foregroundColor(.indigo)
                                .frame(width: 20)
                            Text(total.category.rawValue)
                                .font(.caption)
                                .frame(width: 48, alignment: .leading)
                            ProgressView(value: core.categoryRatio(total.amount))
                                .tint(.indigo)
                            Text(total.amountText)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(width: 70, alignment: .trailing)
                        }
                    }
                    if core.categoryTotals().isEmpty {
                        Text("尚无花费记录。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 10) {
                    Text("行程提示（\(core.conflictCount)）")
                        .font(.headline)
                    if core.conflicts.isEmpty {
                        Text("未发现时间或预算冲突。")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(core.conflicts) { conflict in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: conflict.symbol)
                                    .foregroundColor(.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(conflict.title)
                                        .font(.subheadline.bold())
                                    Text(conflict.message)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }
            .padding(16)
        }
    }

    // MARK: 行程卡片页

    private var cardView: some View {
        ScrollView {
            VStack(spacing: 18) {
                if let trip = core.currentTrip {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("TRIP CARD")
                                .font(.caption.bold())
                                .foregroundColor(.white.opacity(0.8))
                            Spacer()
                            Image(systemName: "suitcase.fill")
                                .foregroundColor(.white.opacity(0.9))
                        }
                        Text(trip.title)
                            .font(.title.bold())
                            .foregroundColor(.white)
                        Text("\(trip.destinationText) · \(trip.dateRangeText)")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.9))
                        HStack(spacing: 12) {
                            cardStat("天数", "\(trip.dayCount)")
                            cardStat("活动", "\(trip.activityCount)")
                            cardStat("花费", trip.totalCostText)
                            cardStat("打包", "\(trip.packedCount)/\(trip.packingTotal)")
                        }
                        Divider()
                            .background(Color.white.opacity(0.4))
                        ForEach(Array(core.daySections.prefix(3))) { day in
                            HStack {
                                Text("D\(day.dayIndex)")
                                    .font(.caption.bold())
                                    .foregroundColor(.white.opacity(0.85))
                                    .frame(width: 28, alignment: .leading)
                                Text(day.themeText)
                                    .font(.subheadline)
                                    .foregroundColor(.white)
                                Spacer()
                                Text("\(day.activityCount) 项")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.8))
                            }
                        }
                        if !trip.note.isEmpty {
                            Text(trip.note)
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.85))
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        LinearGradient(
                            colors: [Color.blue, Color.indigo, Color.purple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 20)
                    )
                    .shadow(radius: 8, y: 4)

                    HStack(spacing: 12) {
                        ShareLink(item: core.exportCardText()) {
                            Label("分享卡片", systemImage: "square.and.arrow.up")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(12)
                                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                        }
                        Button {
                            UIPasteboard.general.string = core.exportCardText()
                            core.announce("行程卡片已复制到剪贴板")
                        } label: {
                            Label("复制", systemImage: "doc.on.doc")
                                .font(.subheadline.bold())
                                .padding(12)
                                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    Text("导出的卡片为纯文本，含每日时间线、花费与打包进度。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                } else {
                    emptyState
                }
            }
            .padding(16)
        }
    }

    // MARK: 空状态与小组件

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "suitcase")
                .font(.system(size: 54))
                .foregroundColor(.blue.opacity(0.6))
            Text("还没有旅行行程")
                .font(.title3.bold())
            Text("创建一段多日行程，安排景点、预算与打包清单。")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button {
                openTripEditorForNew()
            } label: {
                Label("新建行程", systemImage: "plus")
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(Color.blue, in: Capsule())
            }
            Button("载入示例行程") {
                core.loadSample()
            }
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func statCell(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline)
                .foregroundColor(.primary)
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func budgetTile(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(value)
                .font(.title3.bold())
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func cardStat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline.bold())
                .foregroundColor(.white)
            Text(title)
                .font(.caption2)
                .foregroundColor(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 编辑器弹层

    private var tripEditorSheet: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("行程名称", text: $tripTitle)
                    TextField("目的地", text: $tripDestination)
                    DatePicker("出发日期", selection: $tripStartDate, displayedComponents: .date)
                    DatePicker("返程日期", selection: $tripEndDate, displayedComponents: .date)
                }
                Section("预算与备注") {
                    TextField("预算上限", value: $tripBudget, format: .number)
                        .keyboardType(.decimalPad)
                    TextEditor(text: $tripNote)
                        .frame(height: 80)
                }
            }
            .navigationTitle(editingTripID == nil ? "新建行程" : "编辑行程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showTripEditor = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { saveTrip() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var activityEditorSheet: some View {
        NavigationStack {
            Form {
                Section("活动信息") {
                    TextField("名称（如 清水寺）", text: $actTitle)
                    TextField("地点", text: $actLocation)
                    DatePicker("开始时间", selection: $actTime, displayedComponents: .hourAndMinute)
                    Stepper("时长：\(actDuration) 分钟", value: $actDuration, in: 15...480, step: 15)
                    TextField("花费", value: $actCost, format: .number)
                        .keyboardType(.decimalPad)
                    Picker("类别", selection: $actCategory) {
                        ForEach(TripPlannerActivityCategory.allCases) { category in
                            Text(category.rawValue).tag(category)
                        }
                    }
                }
                Section("备注") {
                    TextEditor(text: $actNote)
                        .frame(height: 80)
                }
            }
            .navigationTitle(editingActivityID == nil ? "添加活动" : "编辑活动")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showActivityEditor = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { saveActivity() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var themeEditorSheet: some View {
        NavigationStack {
            Form {
                Section("当天主题") {
                    TextField("如 岚山与金阁寺", text: $themeText)
                }
            }
            .navigationTitle("每日主题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showThemeEditor = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let id = themeDayID {
                            core.setDayTheme(id: id, theme: themeText)
                        }
                        showThemeEditor = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: 交互动作

    private func openTripEditorForNew() {
        editingTripID = nil
        tripTitle = ""
        tripDestination = ""
        tripStartDate = Date()
        tripEndDate = Calendar.current.date(byAdding: .day, value: 4, to: Date()) ?? Date()
        tripBudget = 5000
        tripNote = ""
        showTripEditor = true
    }

    private func openTripEditorForEdit() {
        guard let trip = core.currentTrip else { return }
        editingTripID = trip.id
        tripTitle = trip.title
        tripDestination = trip.destination
        tripStartDate = trip.startDate
        tripEndDate = trip.endDate
        tripBudget = trip.budgetLimit
        tripNote = trip.note
        showTripEditor = true
    }

    private func saveTrip() {
        if let id = editingTripID {
            core.updateTrip(id: id, title: tripTitle, destination: tripDestination, budgetLimit: tripBudget, note: tripNote)
        } else {
            core.createTrip(title: tripTitle, destination: tripDestination, startDate: tripStartDate, endDate: tripEndDate, budgetLimit: tripBudget)
            core.setTripNote(tripNote)
        }
        showTripEditor = false
    }

    private func openActivityEditor(for dayID: UUID) {
        editDayID = dayID
        editingActivityID = nil
        actTitle = ""
        actLocation = ""
        actTime = Date()
        actDuration = 60
        actCost = 0
        actCategory = .sight
        actNote = ""
        showActivityEditor = true
    }

    private func openActivityEditor(dayID: UUID, activity: TripPlannerActivity) {
        editDayID = dayID
        editingActivityID = activity.id
        actTitle = activity.title
        actLocation = activity.location
        var components = DateComponents()
        components.hour = activity.startMinute / 60
        components.minute = activity.startMinute % 60
        actTime = Calendar.current.date(from: components) ?? Date()
        actDuration = activity.durationMinutes
        actCost = activity.cost
        actCategory = activity.category
        actNote = activity.note
        showActivityEditor = true
    }

    private func saveActivity() {
        guard let dayID = editDayID else { return }
        let components = Calendar.current.dateComponents([.hour, .minute], from: actTime)
        let minute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        if let activityID = editingActivityID {
            core.updateActivity(
                dayID: dayID,
                id: activityID,
                title: actTitle,
                location: actLocation,
                startMinute: minute,
                durationMinutes: actDuration,
                cost: actCost,
                category: actCategory,
                note: actNote
            )
        } else {
            core.addActivity(
                dayID: dayID,
                title: actTitle,
                location: actLocation,
                startMinute: minute,
                durationMinutes: actDuration,
                cost: actCost,
                category: actCategory,
                note: actNote
            )
        }
        showActivityEditor = false
    }

    private func openThemeEditor(_ day: TripPlannerDay) {
        themeDayID = day.id
        themeText = day.theme
        showThemeEditor = true
    }

    private func addPackingItem() {
        core.addPackingItem(name: packingName, category: packingCategory, quantity: 1)
        packingName = ""
    }
}
