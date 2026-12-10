import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// ============================================================================
// DashBoardForgeView.swift
// DSHMobile · 可定制数据仪表盘界面
// 部件化组合 / 拖拽排序 / 本地数据源 / 多主题 / 列数切换 / 配置导出导入
// 纯 SwiftUI + Foundation + UIKit，无第三方依赖，无 #Preview，无 iOS 26 API。
// Canvas 只绘制路径与形状，所有文字均通过叠加 Text 视图实现。
// ============================================================================

// MARK: - 拖拽排序代理

struct DashBoardForgeDropDelegate: DropDelegate {
    let targetID: UUID
    let onMove: (UUID, UUID) -> Void

    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: ["public.text"]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? String, let sourceID = UUID(uuidString: text) else { return }
            DispatchQueue.main.async {
                onMove(sourceID, targetID)
            }
        }
        return true
    }
}

// MARK: - 主界面

struct DashBoardForgeView: View {
    @StateObject private var core = DashBoardForgeCore.shared

    @State private var showAddSheet = false
    @State private var showThemeSheet = false
    @State private var showExportSheet = false
    @State private var showFileImporter = false
    @State private var showResetConfirm = false
    @State private var showTitleAlert = false
    @State private var showMessageAlert = false
    @State private var editingID: UUID?

    @State private var draftTitle = ""
    @State private var exportText = ""
    @State private var importMessage = ""

    @State private var editingKind: DashBoardForgeWidgetKind = .numberMetric
    @State private var editTitle = ""
    @State private var editValueText = ""
    @State private var editTargetText = ""
    @State private var editNote = ""
    @State private var editColorHex = "#4F7CFF"
    @State private var editSeriesText = ""

    private var editSheetBinding: Binding<Bool> {
        Binding(get: { editingID != nil }, set: { presented in
            if !presented { editingID = nil }
        })
    }

    // MARK: 主题派生色

    private var themeAccent: Color {
        DashBoardForgeColorBox.color(hex: core.config.theme.accentHex)
    }

    private var themeForeground: Color {
        DashBoardForgeColorBox.color(hex: core.config.theme.foregroundHex)
    }

    private var cardBackground: Color {
        DashBoardForgeColorBox.color(hex: core.config.theme.cardHex)
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                backgroundLayer
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        headerCard
                        controlPanel
                        statsRow
                        sectionHeader
                        if core.filteredWidgets.isEmpty {
                            emptyState
                        } else {
                            widgetGrid
                        }
                        footnote
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 36)
                }
            }
            .navigationTitle("仪表盘工坊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .sheet(isPresented: $showAddSheet) { addWidgetSheet }
            .sheet(isPresented: editSheetBinding) {
                if let id = editingID {
                    editSheet(for: id)
                }
            }
            .sheet(isPresented: $showThemeSheet) { themeSheet }
            .sheet(isPresented: $showExportSheet) { exportSheet }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.json]) { result in
                handleImportResult(result)
            }
            .confirmationDialog("恢复初始仪表盘？", isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("重置全部部件", role: .destructive) { core.resetAll() }
                Button("取消", role: .cancel) {}
            }
            .alert("修改仪表盘名称", isPresented: $showTitleAlert) {
                TextField("名称", text: $draftTitle)
                Button("保存") { core.setTitle(draftTitle) }
                Button("取消", role: .cancel) {}
            }
            .alert("提示", isPresented: $showMessageAlert) {
                Button("好", role: .cancel) {}
            } message: {
                Text(importMessage)
            }
        }
    }

    // MARK: 背景

    private var backgroundLayer: some View {
        LinearGradient(
            colors: [
                DashBoardForgeColorBox.color(hex: core.config.theme.topHex),
                DashBoardForgeColorBox.color(hex: core.config.theme.bottomHex)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    // MARK: 顶部标题卡

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.title2)
                    .foregroundColor(themeAccent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(core.config.dashboardTitle)
                        .font(.title2.weight(.bold))
                        .foregroundColor(themeForeground)
                        .lineLimit(2)
                    Text("部件化组合 · 自定义数据源 · 纯本地存储")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 4)
                Button {
                    draftTitle = core.config.dashboardTitle
                    showTitleAlert = true
                } label: {
                    Image(systemName: "pencil.circle")
                        .font(.title2)
                        .foregroundColor(themeAccent)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                labelChip("主题：\(core.config.theme.name)", systemImage: "paintbrush.fill")
                labelChip("\(core.config.columnCount) 列布局", systemImage: "rectangle.grid.2x2")
                if !core.lastMessage.isEmpty {
                    labelChip(core.lastMessage, systemImage: "checkmark.circle")
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(color: themeAccent.opacity(core.config.theme.isDark ? 0.05 : 0.14), radius: 12, x: 0, y: 6)
    }

    private func labelChip(_ text: String, systemImage: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
            Text(text)
                .lineLimit(1)
        }
        .font(.caption.weight(.medium))
        .foregroundColor(themeForeground.opacity(0.8))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(themeForeground.opacity(0.08))
        .clipShape(Capsule())
    }

    // MARK: 控制面板

    private var controlPanel: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("搜索部件名称或类型", text: $core.searchText)
                    .textFieldStyle(.plain)
                    .foregroundColor(themeForeground)
                if !core.searchText.isEmpty {
                    Button { core.searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
            .background(cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 10) {
                Picker("列数", selection: Binding(
                    get: { core.config.columnCount },
                    set: { core.setColumnCount($0) }
                )) {
                    ForEach(1...3, id: \.self) { count in
                        Text("\(count) 列").tag(count)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Button { showAddSheet = true } label: {
                    Label("添加", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(themeAccent)

                Button {
                    guard let text = UIPasteboard.general.string else {
                        importMessage = "剪贴板中没有可导入的文本"
                        showMessageAlert = true
                        return
                    }
                    core.importJSON(text)
                    importMessage = core.lastMessage
                    showMessageAlert = true
                } label: {
                    Label("粘贴", systemImage: "clipboard")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
                .tint(themeAccent)
            }
        }
    }

    // MARK: 统计概览

    private var statsRow: some View {
        HStack(spacing: 10) {
            statCell(title: "部件总数", value: "\(core.config.widgets.count)", symbol: "square.stack.3d.up")
            statCell(title: "已启用", value: "\(core.enabledWidgets.count)", symbol: "checkmark.circle")
            statCell(title: "平均进度", value: "\(Int((core.averageProgress * 100).rounded()))%", symbol: "percent")
            statCell(title: "图表部件", value: "\(core.chartWidgetCount)", symbol: "chart.bar")
        }
    }

    private func statCell(title: String, value: String, symbol: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundColor(themeAccent)
            Text(value)
                .font(.headline.weight(.bold))
                .foregroundColor(themeForeground)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: 分区标题

    private var sectionHeader: some View {
        HStack(spacing: 10) {
            Text("我的部件")
                .font(.headline)
                .foregroundColor(themeForeground)
            Spacer()
            Button { core.shuffleWidgets() } label: {
                Label("随机重排", systemImage: "shuffle").font(.caption)
            }
            Button { showAddSheet = true } label: {
                Image(systemName: "plus.circle").font(.title3)
            }
        }
        .foregroundColor(themeAccent)
        .buttonStyle(.plain)
        .padding(.top, 4)
    }

    // MARK: 部件网格（长按拖拽可排序）

    private var widgetGrid: some View {
        let count = min(max(core.config.columnCount, 1), 3)
        let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
        return LazyVGrid(columns: gridColumns, spacing: 12) {
            ForEach(core.config.widgets) { widget in
                widgetCard(widget)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: core.config.widgets.map(\.id))
    }

    private func widgetCard(_ widget: DashBoardForgeWidget) -> some View {
        let accent = DashBoardForgeColorBox.color(hex: widget.colorHex)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: widget.kind.symbol)
                    .font(.subheadline)
                    .foregroundColor(accent)
                Text(widget.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(themeForeground)
                    .lineLimit(1)
                Spacer(minLength: 0)
                widgetMenu(widget)
            }
            widgetBody(widget, accent: accent)
            if widget.kind == .numberMetric || widget.kind == .todoCount {
                Divider().opacity(0.4)
                stepperRow(widget, accent: accent)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(core.draggingWidgetID == widget.id ? accent : Color.clear, lineWidth: 2)
        )
        .shadow(color: themeAccent.opacity(0.10), radius: 8, x: 0, y: 4)
        .opacity(widget.isEnabled ? 1 : 0.45)
        .onDrag {
            core.draggingWidgetID = widget.id
            let provider = NSItemProvider()
            provider.registerObject(widget.id.uuidString as NSString, visibility: .all)
            return provider
        }
        .onDrop(of: ["public.text"], delegate: DashBoardForgeDropDelegate(targetID: widget.id) { sourceID, targetID in
            core.moveWidget(sourceID: sourceID, targetID: targetID)
        })
    }

    @ViewBuilder
    private func widgetMenu(_ widget: DashBoardForgeWidget) -> some View {
        Menu {
            Button {
                prepareEdit(widget)
                editingID = widget.id
            } label: {
                Label("配置部件", systemImage: "slider.horizontal.3")
            }
            Button { core.duplicateWidget(id: widget.id) } label: {
                Label("复制部件", systemImage: "doc.on.doc")
            }
            Button { core.moveWidget(id: widget.id, offset: -1) } label: {
                Label("上移", systemImage: "arrow.up")
            }
            Button { core.moveWidget(id: widget.id, offset: 1) } label: {
                Label("下移", systemImage: "arrow.down")
            }
            Button { core.toggleEnabled(id: widget.id) } label: {
                Label(widget.isEnabled ? "停用" : "启用",
                      systemImage: widget.isEnabled ? "eye.slash" : "eye")
            }
            Divider()
            Button(role: .destructive) {
                core.removeWidget(id: widget.id)
            } label: {
                Label("删除部件", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .foregroundColor(.secondary)
        }
    }

    // MARK: 按部件类型分发内容

    @ViewBuilder
    private func widgetBody(_ widget: DashBoardForgeWidget, accent: Color) -> some View {
        switch widget.kind {
        case .numberMetric:
            numberBody(widget, accent: accent)
        case .progressRing:
            ringBody(widget, accent: accent)
        case .miniLine:
            lineBody(widget, accent: accent)
        case .barChart:
            barBody(widget, accent: accent)
        case .todoCount:
            todoBody(widget, accent: accent)
        case .quote:
            quoteBody(widget, accent: accent)
        }
    }

    private func numberBody(_ widget: DashBoardForgeWidget, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(formatted(widget.value))
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundColor(accent)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(widget.note.isEmpty ? "手动录入数值" : widget.note)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func ringBody(_ widget: DashBoardForgeWidget, accent: Color) -> some View {
        ZStack {
            Canvas { context, size in
                let lineWidth: CGFloat = 12
                let radius = min(size.width, size.height) / 2 - lineWidth / 2 - 2
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                var track = Path()
                track.addArc(center: center, radius: radius,
                             startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
                context.stroke(track, with: .color(Color.gray.opacity(0.22)), lineWidth: lineWidth)
                let progress = widget.progress
                if progress > 0 {
                    var arc = Path()
                    arc.addArc(center: center, radius: radius,
                               startAngle: .degrees(-90),
                               endAngle: .degrees(-90 + 360 * progress),
                               clockwise: false)
                    context.stroke(arc, with: .color(accent), lineWidth: lineWidth)
                }
            }
            .frame(height: 110)
            VStack(spacing: 2) {
                Text("\(Int((widget.progress * 100).rounded()))%")
                    .font(.title2.weight(.bold))
                    .foregroundColor(themeForeground)
                Text("\(formatted(widget.value)) / \(formatted(widget.target))")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func lineBody(_ widget: DashBoardForgeWidget, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let values = widget.series
                    guard values.count > 1 else { return }
                    let minValue = values.min() ?? 0
                    let maxValue = values.max() ?? 1
                    let range = max(maxValue - minValue, 1e-6)
                    let stepX = size.width / CGFloat(values.count - 1)
                    var path = Path()
                    for (index, raw) in values.enumerated() {
                        let x = CGFloat(index) * stepX
                        let ratio = (CGFloat(raw) - CGFloat(minValue)) / CGFloat(range)
                        let y = size.height - 8 - ratio * (size.height - 16)
                        let point = CGPoint(x: x, y: y)
                        if index == 0 {
                            path.move(to: point)
                        } else {
                            path.addLine(to: point)
                        }
                    }
                    context.stroke(path, with: .color(accent), lineWidth: 2.5)
                    if let last = values.last {
                        let ratio = (CGFloat(last) - CGFloat(minValue)) / CGFloat(range)
                        let y = size.height - 8 - ratio * (size.height - 16)
                        let dot = Path(ellipseIn: CGRect(x: size.width - 6, y: y - 6, width: 12, height: 12))
                        context.fill(dot, with: .color(accent))
                    }
                }
                .frame(height: 88)
                Text("最新 \(formatted(widget.series.last ?? 0))")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(cardBackground.opacity(0.88))
                    .clipShape(Capsule())
            }
            Text(widget.note.isEmpty ? "自定义序列数据" : widget.note)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
    }

    private func barBody(_ widget: DashBoardForgeWidget, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Canvas { context, size in
                let values = widget.series
                guard !values.isEmpty else { return }
                let maxValue = max(values.max() ?? 1, 1e-6)
                let slot = size.width / CGFloat(values.count)
                let barWidth = slot * 0.6
                for (index, raw) in values.enumerated() {
                    let ratio = CGFloat(raw) / CGFloat(maxValue)
                    let height = max(2, ratio * (size.height - 12))
                    let rect = CGRect(
                        x: CGFloat(index) * slot + (slot - barWidth) / 2,
                        y: size.height - height,
                        width: barWidth,
                        height: height
                    )
                    let bar = Path(roundedRect: rect, cornerRadius: 3)
                    context.fill(bar, with: .color(accent.opacity(index % 2 == 0 ? 1.0 : 0.62)))
                }
            }
            .frame(height: 88)
            HStack {
                Text("最小 \(formatted(widget.series.min() ?? 0))")
                Spacer()
                Text("最大 \(formatted(widget.series.max() ?? 0))")
            }
            .font(.caption2)
            .foregroundColor(.secondary)
        }
    }

    private func todoBody(_ widget: DashBoardForgeWidget, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(Int(widget.value)) / \(Int(widget.target)) 已完成")
                .font(.title3.weight(.bold))
                .foregroundColor(themeForeground)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(themeForeground.opacity(0.12))
                    Capsule().fill(accent)
                        .frame(width: max(0, geometry.size.width * CGFloat(widget.progress)))
                }
            }
            .frame(height: 10)
            Text(widget.note.isEmpty ? "手动录入进度" : widget.note)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func quoteBody(_ widget: DashBoardForgeWidget, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "quote.opening")
                .foregroundColor(accent.opacity(0.75))
            Text(widget.note.isEmpty ? "留白也是一种设计。" : widget.note)
                .font(.body.italic())
                .foregroundColor(themeForeground)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            Button { core.randomizeQuote(id: widget.id) } label: {
                Label("换一句", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .tint(accent)
        }
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
    }

    private func stepperRow(_ widget: DashBoardForgeWidget, accent: Color) -> some View {
        HStack(spacing: 8) {
            Button {
                core.adjustValue(id: widget.id, delta: widget.kind == .todoCount ? -1 : -100)
            } label: {
                Image(systemName: "minus.circle")
            }
            Spacer()
            Text(widget.kind == .todoCount ? "计数 ±1" : "数值 ±100")
                .font(.caption2)
                .foregroundColor(.secondary)
            Spacer()
            Button {
                core.adjustValue(id: widget.id, delta: widget.kind == .todoCount ? 1 : 100)
            } label: {
                Image(systemName: "plus.circle")
            }
        }
        .font(.title3)
        .foregroundColor(accent)
        .buttonStyle(.plain)
    }

    // MARK: 空状态 / 脚注

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 40))
                .foregroundColor(themeAccent.opacity(0.6))
            Text(core.searchText.isEmpty ? "还没有部件" : "没有匹配的部件")
                .font(.headline)
                .foregroundColor(themeForeground)
            Text("点击「添加」从六类部件中挑选，组合你的数据驾驶舱。")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button { showAddSheet = true } label: {
                Label("添加部件", systemImage: "plus.circle.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(themeAccent)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var footnote: some View {
        Text("提示：长按并拖动卡片可调整顺序；部件菜单支持配置、复制、上下移动、停用与删除。所有数据仅保存在本机 UserDefaults。")
            .font(.caption2)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
    }

    // MARK: 工具栏

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button { showFileImporter = true } label: {
                Image(systemName: "square.and.arrow.down")
            }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            HStack(spacing: 14) {
                Button { showThemeSheet = true } label: {
                    Image(systemName: "paintpalette")
                }
                Button {
                    exportText = core.exportJSON()
                    showExportSheet = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                Button { showResetConfirm = true } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
            }
        }
    }

    // MARK: 添加部件面板

    private var addWidgetSheet: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(DashBoardForgeWidgetKind.allCases) { kind in
                        Button {
                            core.addWidget(kind: kind)
                            showAddSheet = false
                        } label: {
                            VStack(spacing: 8) {
                                Image(systemName: kind.symbol)
                                    .font(.title)
                                    .foregroundColor(themeAccent)
                                Text(kind.displayName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(themeForeground)
                                Text(kind.hint)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity, minHeight: 118)
                            .padding(10)
                            .background(cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .background(backgroundLayer)
            .navigationTitle("添加部件")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showAddSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: 部件配置面板

    private func prepareEdit(_ widget: DashBoardForgeWidget) {
        editingKind = widget.kind
        editTitle = widget.title
        editValueText = String(widget.value)
        editTargetText = String(widget.target)
        editNote = widget.note
        editColorHex = widget.colorHex
        editSeriesText = widget.series.map { String($0) }.joined(separator: ",")
    }

    private func saveEdit() {
        guard let id = editingID else { return }
        let series = editSeriesText
            .split(separator: ",")
            .compactMap { Double(String($0).trimmingCharacters(in: .whitespaces)) }
        core.updateWidget(
            id: id,
            title: editTitle,
            value: Double(editValueText) ?? 0,
            target: Double(editTargetText) ?? 0,
            colorHex: editColorHex,
            series: series,
            note: editNote
        )
        editingID = nil
    }

    private func editSheet(for id: UUID) -> some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("部件名称", text: $editTitle)
                    HStack(spacing: 10) {
                        ForEach(DashBoardForgePalette.swatches) { swatch in
                            Button {
                                editColorHex = swatch.hex
                            } label: {
                                Circle()
                                    .fill(DashBoardForgeColorBox.color(hex: swatch.hex))
                                    .frame(width: 26, height: 26)
                                    .overlay(
                                        Circle()
                                            .stroke(editColorHex == swatch.hex ? Color.primary : Color.clear, lineWidth: 2)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(swatch.name)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("本地数据源") {
                    switch editingKind {
                    case .numberMetric, .progressRing, .todoCount:
                        HStack {
                            Text("当前数值")
                            Spacer()
                            TextField("0", text: $editValueText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 120)
                        }
                        HStack {
                            Text(editingKind == .todoCount ? "总任务数" : "目标值")
                            Spacer()
                            TextField("0", text: $editTargetText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 120)
                        }
                    case .miniLine, .barChart:
                        TextField("序列数值，用英文逗号分隔", text: $editSeriesText)
                            .font(.system(.body, design: .monospaced))
                        Text("示例：32,41,38,55,49,67,72（最多 16 项）")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    case .quote:
                        TextField("激励语内容", text: $editNote, axis: .vertical)
                            .lineLimit(2...4)
                    }
                }

                if editingKind != .quote {
                    Section("备注") {
                        TextField("补充说明（可选）", text: $editNote, axis: .vertical)
                            .lineLimit(2...4)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        core.resetWidget(id: id)
                        editingID = nil
                    } label: {
                        Label("恢复该部件默认值", systemImage: "arrow.counterclockwise")
                    }
                }
            }
            .navigationTitle("配置部件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { editingID = nil }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") { saveEdit() }
                }
            }
        }
        .presentationDetents([.large])
    }

    // MARK: 主题面板

    private var themeSheet: some View {
        NavigationStack {
            List {
                Section("外观主题") {
                    ForEach(DashBoardForgeTheme.allCases) { theme in
                        Button {
                            core.setTheme(theme)
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    LinearGradient(
                                        colors: [
                                            DashBoardForgeColorBox.color(hex: theme.topHex),
                                            DashBoardForgeColorBox.color(hex: theme.accentHex)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                    if core.config.theme == theme {
                                        Image(systemName: "checkmark")
                                            .foregroundColor(.white)
                                            .shadow(radius: 2)
                                    }
                                }
                                .frame(width: 46, height: 34)
                                .clipShape(RoundedRectangle(cornerRadius: 8))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(theme.name)
                                        .foregroundColor(.primary)
                                    Text("强调色 \(theme.accentHex)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                        }
                    }
                }
                Section("布局列数") {
                    Stepper("当前：\(core.config.columnCount) 列", value: Binding(
                        get: { core.config.columnCount },
                        set: { core.setColumnCount($0) }
                    ), in: 1...3)
                    Text("单列适合大屏阅读，三列适合快速总览。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("主题与布局")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showThemeSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: 导出面板

    private var exportSheet: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Text("将下方 JSON 保存为 .json 文件，之后点击左上角导入按钮即可恢复整套仪表盘配置。")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ScrollView {
                    Text(exportText)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(12)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 12))

                HStack(spacing: 12) {
                    ShareLink(item: exportText, preview: SharePreview(
                        "DashBoardForge 配置",
                        image: Image(systemName: "square.grid.2x2")
                    )) {
                        Label("分享", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(themeAccent)

                    Button {
                        UIPasteboard.general.string = exportText
                        importMessage = "配置 JSON 已复制到剪贴板"
                        showMessageAlert = true
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(themeAccent)
                }
                Spacer(minLength: 0)
            }
            .padding()
            .background(backgroundLayer)
            .navigationTitle("导出配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showExportSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: 文件导入

    private func handleImportResult(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            guard url.startAccessingSecurityScopedResource() else {
                importMessage = "无法访问所选文件"
                showMessageAlert = true
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            do {
                let data = try Data(contentsOf: url)
                if core.importData(data) {
                    showFileImporter = false
                }
                importMessage = core.lastMessage
                showMessageAlert = true
            } catch {
                importMessage = "读取文件失败：\(error.localizedDescription)"
                showMessageAlert = true
            }
        case .failure(let error):
            importMessage = "选择文件失败：\(error.localizedDescription)"
            showMessageAlert = true
        }
    }

    // MARK: 数值格式化

    private func formatted(_ value: Double) -> String {
        if abs(value) >= 10000 {
            return String(format: "%.1f万", value / 10000)
        }
        if value == value.rounded() {
            return String(format: "%.0f", value)
        }
        return String(format: "%.1f", value)
    }
}
