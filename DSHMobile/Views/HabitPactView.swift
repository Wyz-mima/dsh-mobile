import SwiftUI
import Foundation

// MARK: - 颜色工具（私有扩展，避免与工程其他文件重名）
private extension Color {
    init(habitPactHex hex: String) {
        let raw = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var number: UInt64 = 0
        Scanner(string: raw).scanHexInt64(&number)
        let r = Double((number >> 16) & 0xFF) / 255.0
        let g = Double((number >> 8) & 0xFF) / 255.0
        let b = Double(number & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

// MARK: - 主界面

struct HabitPactView: View {
    @StateObject private var core = HabitPactCore.shared

    @State private var searchText = ""
    @State private var selectedCategoryId: UUID? = nil
    @State private var showArchived = false
    @State private var showAddSheet = false
    @State private var editingContract: HabitPactContract? = nil
    @State private var detailContract: HabitPactContract? = nil
    @State private var showLedger = false
    @State private var showCategoryManager = false
    @State private var confirmSettle: HabitPactContract? = nil
    @State private var confirmDelete: HabitPactContract? = nil
    @State private var headerAnimated = false

    private var visibleContracts: [HabitPactContract] {
        core.filteredContracts(
            categoryId: selectedCategoryId,
            searchText: searchText,
            includeArchived: showArchived
        )
    }

    private var activeGroup: [HabitPactContract] {
        visibleContracts.filter { core.status(of: $0) == .active }
    }

    private var otherGroup: [HabitPactContract] {
        visibleContracts.filter {
            let status = core.status(of: $0)
            return status == .upcoming || status == .expired || status == .settled
        }
    }

    private var archivedGroup: [HabitPactContract] {
        visibleContracts.filter { core.status(of: $0) == .archived }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [Color(habitPactHex: "#F5F7FC"), Color(habitPactHex: "#E8EFFB")],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                VStack(spacing: 12) {
                    summaryHeader
                    categoryFilterBar
                    contractList
                }
            }
            .navigationTitle("习惯契约")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .searchable(text: $searchText, prompt: "搜索契约名称或备注")
            .sheet(isPresented: $showAddSheet) {
                HabitPactEditView(core: core, editing: nil)
            }
            .sheet(item: $editingContract) { contract in
                HabitPactEditView(core: core, editing: contract)
            }
            .sheet(item: $detailContract) { contract in
                HabitPactDetailView(core: core, contract: contract)
            }
            .sheet(isPresented: $showLedger) {
                HabitPactLedgerView(core: core)
            }
            .sheet(isPresented: $showCategoryManager) {
                HabitPactCategoryManagerView(core: core)
            }
            .confirmationDialog(
                "结算契约",
                isPresented: Binding(
                    get: { confirmSettle != nil },
                    set: { if !$0 { confirmSettle = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = confirmSettle {
                    Button("确认结算", role: .destructive) {
                        core.settleContract(target)
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                if let target = confirmSettle {
                    Text(settleMessage(for: target))
                }
            }
            .confirmationDialog(
                "删除契约",
                isPresented: Binding(
                    get: { confirmDelete != nil },
                    set: { if !$0 { confirmDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = confirmDelete {
                    Button("删除", role: .destructive) {
                        core.deleteContract(target)
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("删除后该契约及关联积流水将被移除，且不可恢复。")
            }
            .onAppear {
                withAnimation(.easeOut(duration: 0.5)) { headerAnimated = true }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button { showLedger = true } label: {
                Label("积分流水", systemImage: "list.bullet.rectangle")
            }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            HStack(spacing: 14) {
                Button { showCategoryManager = true } label: {
                    Image(systemName: "square.grid.2x2")
                }
                Button { showAddSheet = true } label: {
                    Image(systemName: "plus.circle.fill")
                }
            }
        }
    }

    private func settleMessage(for contract: HabitPactContract) -> String {
        let preview = core.settlementPreview(for: contract)
        return "完成 \(preview.completed) 天 / 缺勤 \(preview.missed) 天；奖励 \(preview.reward) 分，违约扣 \(preview.penalty) 分，全勤奖 \(preview.bonus) 分。"
    }

    // MARK: 概览卡片

    private var summaryHeader: some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("积分总余额")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("\(core.totalBalance)")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(Color(habitPactHex: "#3B5BDB"))
                        .scaleEffect(headerAnimated ? 1 : 0.85)
                        .opacity(headerAnimated ? 1 : 0)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("今日已打卡")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("\(core.todayCheckInCount) 项")
                        .font(.headline)
                        .foregroundColor(.primary)
                }
            }

            HStack(spacing: 10) {
                statTile(
                    title: "进行中",
                    value: "\(core.contracts.filter { core.status(of: $0) == .active }.count)",
                    color: "#39B57A"
                )
                statTile(
                    title: "契约总数",
                    value: "\(core.contracts.count)",
                    color: "#5B8DEF"
                )
                statTile(
                    title: "待结算",
                    value: "\(core.contracts.filter { core.status(of: $0) == .expired }.count)",
                    color: "#F5A623"
                )
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal, 16)
    }

    private func statTile(title: String, value: String, color: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.title3.bold())
                .foregroundColor(Color(habitPactHex: color))
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color(habitPactHex: color).opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: 分类筛选

    private var categoryFilterBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("分类筛选")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(showArchived ? "隐藏归档" : "显示归档") {
                    withAnimation { showArchived.toggle() }
                }
                .font(.caption)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(
                        id: nil,
                        name: "全部",
                        symbol: "square.stack.3d.up.fill",
                        color: "#8E8E93"
                    )
                    ForEach(core.categories) { category in
                        filterChip(
                            id: category.id,
                            name: category.name,
                            symbol: category.symbol,
                            color: category.colorHex
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 16)
    }

    private func filterChip(id: UUID?, name: String, symbol: String, color: String) -> some View {
        let selected = selectedCategoryId == id
        return Button {
            withAnimation { selectedCategoryId = id }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(name)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                selected
                    ? Color(habitPactHex: color)
                    : Color(.systemBackground).opacity(0.75),
                in: Capsule()
            )
            .foregroundColor(selected ? .white : Color(habitPactHex: color))
        }
        .buttonStyle(.plain)
    }

    // MARK: 契约列表

    private var contractList: some View {
        List {
            if !activeGroup.isEmpty {
                Section {
                    ForEach(activeGroup) { contract in
                        contractRow(contract)
                    }
                } header: {
                    Text("进行中 · \(activeGroup.count)")
                }
            }

            if !otherGroup.isEmpty {
                Section {
                    ForEach(otherGroup) { contract in
                        contractRow(contract)
                    }
                } header: {
                    Text("其他状态 · \(otherGroup.count)")
                }
            }

            if !archivedGroup.isEmpty {
                Section {
                    ForEach(archivedGroup) { contract in
                        contractRow(contract)
                    }
                } header: {
                    Text("已归档 · \(archivedGroup.count)")
                }
            }

            if visibleContracts.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text(searchText.isEmpty ? "还没有契约，点击右上角 + 创建" : "没有匹配的契约")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .animation(.default, value: selectedCategoryId)
    }

    private func contractRow(_ contract: HabitPactContract) -> some View {
        let category = core.category(for: contract)
        let accent = Color(habitPactHex: category?.colorHex ?? "#5B8DEF")
        let checked = core.isCheckedIn(contract)

        return HStack(spacing: 12) {
            Button {
                withAnimation(.spring(response: 0.3)) {
                    _ = core.toggleCheckIn(for: contract)
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(checked ? accent : Color.clear)
                        .frame(width: 38, height: 38)
                    Circle()
                        .stroke(accent, lineWidth: 2)
                        .frame(width: 38, height: 38)
                    if checked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
            }
            .buttonStyle(.plain)

            Button {
                detailContract = contract
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(contract.title)
                            .font(.headline)
                            .lineLimit(1)
                        statusBadge(core.status(of: contract))
                    }
                    HStack(spacing: 10) {
                        Label("\(core.streak(for: contract))天", systemImage: "flame.fill")
                        Label("\(core.completedCount(for: contract))/\(contract.durationDays)", systemImage: "checkmark.circle")
                        Label("+\(contract.rewardPerCheckIn)/-\(contract.penaltyPerMiss)", systemImage: "scalemass")
                    }
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    ProgressView(value: core.progress(for: contract))
                        .tint(accent)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                confirmDelete = contract
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                core.toggleArchive(contract)
            } label: {
                Label(contract.isArchived ? "恢复" : "归档", systemImage: "archivebox")
            }
            .tint(.orange)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                core.toggleCheckIn(for: contract)
            } label: {
                Label("打卡", systemImage: "checkmark")
            }
            .tint(.green)
        }
        .contextMenu {
            Button {
                detailContract = contract
            } label: {
                Label("查看详情", systemImage: "calendar")
            }
            Button {
                editingContract = contract
            } label: {
                Label("编辑契约", systemImage: "pencil")
            }
        }
    }

    private func statusBadge(_ status: HabitPactStatus) -> some View {
        let text: String
        let color: String
        switch status {
        case .active: text = "进行中"; color = "#39B57A"
        case .upcoming: text = "未开始"; color = "#8E8E93"
        case .expired: text = "待结算"; color = "#F5A623"
        case .settled: text = "已结算"; color = "#5B8DEF"
        case .archived: text = "已归档"; color = "#9B7EDE"
        }
        return Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundColor(Color(habitPactHex: color))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color(habitPactHex: color).opacity(0.12), in: Capsule())
    }
}

// MARK: - 新建 / 编辑契约

struct HabitPactEditView: View {
    @ObservedObject var core: HabitPactCore
    let editing: HabitPactContract?

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var note = ""
    @State private var categoryId = UUID()
    @State private var reward = 10
    @State private var penalty = 5
    @State private var duration = 21
    @State private var startDate = Date()

    private var isEditing: Bool { editing != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("契约名称，如：每天阅读30分钟", text: $title)
                    TextField("备注（可选）", text: $note)
                    Picker("分类", selection: $categoryId) {
                        ForEach(core.categories) { category in
                            Text(category.name).tag(category.id)
                        }
                    }
                }

                Section("奖惩规则") {
                    Stepper(value: $reward, in: 1...100) {
                        HStack {
                            Text("每日打卡奖励")
                            Spacer()
                            Text("+\(reward) 分").foregroundColor(.green)
                        }
                    }
                    Stepper(value: $penalty, in: 0...100) {
                        HStack {
                            Text("缺勤违约扣分")
                            Spacer()
                            Text("-\(penalty) 分").foregroundColor(.red)
                        }
                    }
                    Stepper(value: $duration, in: 1...365) {
                        HStack {
                            Text("契约天数")
                            Spacer()
                            Text("\(duration) 天").foregroundColor(.secondary)
                        }
                    }
                }

                Section("时间") {
                    DatePicker("开始日期", selection: $startDate, displayedComponents: .date)
                }

                if isEditing {
                    Section {
                        Button("删除此契约", role: .destructive) {
                            if let editing {
                                core.deleteContract(editing)
                            }
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "编辑契约" : "新建契约")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear(perform: prepare)
        }
    }

    private func prepare() {
        if let editing {
            title = editing.title
            note = editing.note
            categoryId = editing.categoryId
            reward = editing.rewardPerCheckIn
            penalty = editing.penaltyPerMiss
            duration = editing.durationDays
            startDate = editing.startDate
        } else if let first = core.categories.first {
            categoryId = first.id
        }
    }

    private func save() {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        if var editing {
            editing.title = cleanTitle
            editing.note = note
            editing.categoryId = categoryId
            editing.rewardPerCheckIn = reward
            editing.penaltyPerMiss = penalty
            editing.durationDays = duration
            editing.startDate = startDate
            core.updateContract(editing)
        } else {
            core.addContract(
                title: cleanTitle,
                categoryId: categoryId,
                note: note,
                rewardPerCheckIn: reward,
                penaltyPerMiss: penalty,
                durationDays: duration,
                startDate: startDate
            )
        }
        dismiss()
    }
}

// MARK: - 契约详情（统计 + 日历热力 + 结算）

struct HabitPactDetailView: View {
    @ObservedObject var core: HabitPactCore
    let contract: HabitPactContract

    @Environment(\.dismiss) private var dismiss
    @State private var showSettleConfirm = false

    private var current: HabitPactContract {
        core.contracts.first { $0.id == contract.id } ?? contract
    }
    private var category: HabitPactCategory? { core.category(for: current) }
    private var status: HabitPactStatus { core.status(of: current) }
    private var heatDays: [HabitPactHeatDay] { core.heatmapDays(for: current, count: 35) }
    private var preview: HabitPactSettlement { core.settlementPreview(for: current) }
    private var accent: Color { Color(habitPactHex: category?.colorHex ?? "#5B8DEF") }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    detailHeader
                    statsGrid
                    heatmapCard
                    settlementCard

                    if status == .expired && !current.isSettled {
                        Button {
                            showSettleConfirm = true
                        } label: {
                            HStack {
                                Image(systemName: "swift")
                                Text("立即结算契约")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color(habitPactHex: "#F5A623"), in: RoundedRectangle(cornerRadius: 12))
                            .foregroundColor(.white)
                        }
                    }

                    if current.isSettled {
                        HStack {
                            Image(systemName: "checkmark.seal.fill")
                            Text("该契约已完成结算")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.blue)
                    }
                }
                .padding(16)
            }
            .navigationTitle("契约详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .confirmationDialog("确认结算", isPresented: $showSettleConfirm, titleVisibility: .visible) {
                Button("确认结算", role: .destructive) {
                    core.settleContract(current)
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("结算后不可撤销：缺勤 \(preview.missed) 天将扣 \(preview.penalty) 分，全勤则奖励 \(preview.bonus) 分。")
            }
        }
    }

    private var detailHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: category?.symbol ?? "star.fill")
                    .foregroundColor(accent)
                Text(current.title)
                    .font(.title2.bold())
                Spacer()
                statusBadgeView(status)
            }
            if !current.note.isEmpty {
                Text(current.note)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            HStack(spacing: 4) {
                Text("剩余 \(core.daysRemaining(for: current)) 天")
                Text("·")
                Text("共 \(current.durationDays) 天")
            }
            .font(.caption)
            .foregroundColor(.secondary)
            ProgressView(value: core.progress(for: current))
                .tint(accent)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var statsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            detailStat(title: "连续打卡", value: "\(core.streak(for: current)) 天", symbol: "flame.fill", color: "#FF5A6E")
            detailStat(title: "已完成", value: "\(core.completedCount(for: current)) 天", symbol: "checkmark.circle.fill", color: "#39B57A")
            detailStat(title: "已缺勤", value: "\(core.missedCount(for: current)) 天", symbol: "exclamationmark.triangle.fill", color: "#F5A623")
            detailStat(title: "累计奖励", value: "+\(preview.reward) 分", symbol: "star.fill", color: "#5B8DEF")
        }
    }

    private func detailStat(title: String, value: String, symbol: String, color: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: symbol)
                    .foregroundColor(Color(habitPactHex: color))
                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Text(value)
                .font(.title3.bold())
                .foregroundColor(Color(habitPactHex: color))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var heatmapCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("日历热力回顾（近 35 天）")
                .font(.subheadline.weight(.semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                ForEach(heatDays) { day in
                    heatCell(day)
                }
            }
            HStack(spacing: 12) {
                legend(Color(habitPactHex: category?.colorHex ?? "#5B8DEF"), text: "已打卡")
                legend(Color(habitPactHex: "#F2C4C8"), text: "缺勤")
                legend(Color(.systemGray4), text: "无契约")
            }
            .font(.caption2)
            .foregroundColor(.secondary)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func heatCell(_ day: HabitPactHeatDay) -> some View {
        let isFuture = day.key > core.dateKey(Date())
        let fill: Color = day.isCheckedIn
            ? accent
            : (day.isWithinContract ? Color(habitPactHex: "#F2C4C8") : Color(.systemGray5))
        return Button {
            if !isFuture {
                withAnimation(.easeInOut(duration: 0.2)) {
                    core.toggleCheckIn(for: current, on: day.date)
                }
            }
        } label: {
            RoundedRectangle(cornerRadius: 5)
                .fill(fill)
                .aspectRatio(1, contentMode: .fit)
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(day.key == core.dateKey(Date()) ? Color.primary : Color.clear, lineWidth: 1.5)
                )
                .opacity(isFuture ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
    }

    private func legend(_ color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: 12, height: 12)
            Text(text)
        }
    }

    private var settlementCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("到期结算预览")
                .font(.subheadline.weight(.semibold))
            HStack { Text("完成奖励"); Spacer(); Text("+\(preview.reward)").foregroundColor(.green) }
            HStack { Text("违约扣款"); Spacer(); Text("-\(preview.penalty)").foregroundColor(.red) }
            HStack { Text("全勤奖励"); Spacer(); Text("+\(preview.bonus)").foregroundColor(.blue) }
            Divider()
            HStack {
                Text("结算净收益").fontWeight(.semibold)
                Spacer()
                Text("\(preview.net >= 0 ? "+" : "")\(preview.net)")
                    .fontWeight(.bold)
                    .foregroundColor(preview.net >= 0 ? .green : .red)
            }
        }
        .font(.subheadline)
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func statusBadgeView(_ status: HabitPactStatus) -> some View {
        let text: String
        switch status {
        case .active: text = "进行中"
        case .upcoming: text = "未开始"
        case .expired: text = "待结算"
        case .settled: text = "已结算"
        case .archived: text = "已归档"
        }
        return Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(accent.opacity(0.15), in: Capsule())
            .foregroundColor(accent)
    }
}

// MARK: - 积分流水

struct HabitPactLedgerView: View {
    @ObservedObject var core: HabitPactCore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("当前积分余额")
                        Spacer()
                        Text("\(core.totalBalance) 分")
                            .font(.title2.bold())
                            .foregroundColor(.blue)
                    }
                }
                Section("流水记录") {
                    if core.ledgerEntries.isEmpty {
                        Text("暂无流水，先去打卡吧")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(core.ledgerEntries.sorted { $0.createdAt > $1.createdAt }) { entry in
                            HStack(spacing: 10) {
                                Image(systemName: symbol(for: entry.kind))
                                    .foregroundColor(entry.points >= 0 ? .green : .red)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.reason)
                                        .font(.subheadline)
                                    Text(entry.contractTitle)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Text("\(entry.points >= 0 ? "+" : "")\(entry.points)")
                                    .font(.headline)
                                    .foregroundColor(entry.points >= 0 ? .green : .red)
                            }
                        }
                    }
                }
            }
            .navigationTitle("积分流水")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func symbol(for kind: HabitPactLedgerKind) -> String {
        switch kind {
        case .checkin: return "checkmark.circle.fill"
        case .penalty: return "exclamationmark.triangle.fill"
        case .bonus: return "star.fill"
        }
    }
}

// MARK: - 分类管理

struct HabitPactCategoryManagerView: View {
    @ObservedObject var core: HabitPactCore
    @Environment(\.dismiss) private var dismiss

    @State private var newName = ""
    @State private var newSymbol = "star.fill"
    @State private var newColor = "#9B7EDE"

    private let symbols = ["star.fill", "heart.fill", "book.fill", "figure.walk", "house.fill", "bolt.fill", "leaf.fill", "dumbbell.fill"]
    private let colors = ["#FF5A6E", "#5B8DEF", "#39B57A", "#F5A623", "#9B7EDE", "#20B2AA"]

    var body: some View {
        NavigationStack {
            List {
                Section("现有分类（左滑可删除）") {
                    ForEach(core.categories) { category in
                        HStack(spacing: 10) {
                            Image(systemName: category.symbol)
                                .foregroundColor(Color(habitPactHex: category.colorHex))
                            Text(category.name)
                            Spacer()
                            Text("\(core.contracts.filter { $0.categoryId == category.id }.count) 项契约")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .onDelete { indexSet in
                        let targets = indexSet.compactMap { index -> HabitPactCategory? in
                            core.categories.indices.contains(index) ? core.categories[index] : nil
                        }
                        targets.forEach { core.deleteCategory($0) }
                    }
                }

                Section("新增分类") {
                    TextField("分类名称", text: $newName)
                    Picker("图标", selection: $newSymbol) {
                        ForEach(symbols, id: \.self) { symbol in
                            Label(symbol, systemImage: symbol).tag(symbol)
                        }
                    }
                    Picker("颜色", selection: $newColor) {
                        ForEach(colors, id: \.self) { color in
                            HStack {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color(habitPactHex: color))
                                    .frame(width: 14, height: 14)
                                Text(color)
                            }
                            .tag(color)
                        }
                    }
                    Button("添加分类") { addCategory() }
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("分类管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func addCategory() {
        core.addCategory(name: newName, symbol: newSymbol, colorHex: newColor)
        newName = ""
    }
}
