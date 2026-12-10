import Foundation
import SwiftUI

/// 磁吸拖拽网格布局实验室：自由拖拽卡片、自动磁吸对齐、弹簧回弹、网格配置与 JSON 导出
struct MagneticGridView: View {
    @StateObject private var core = MagneticGridCore.shared

    @State private var stageWidth: CGFloat = 320
    @State private var showExportSheet = false
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    headerBanner
                    magneticStageCard
                    gridConfigSection
                    selectedCardEditor
                    cardManagementSection
                    statisticsSection
                    actionSection
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("磁吸网格实验室")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        core.addCard()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .accessibilityLabel("新增卡片")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        core.generateExportJSON()
                        showExportSheet = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("导出 JSON")
                }
            }
            .sheet(isPresented: $showExportSheet) {
                exportSheet
            }
            .alert("清空所有卡片？", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    core.clearCards()
                }
            } message: {
                Text("此操作会移除全部卡片，网格配置会保留。")
            }
        }
    }

    // MARK: - 顶部横幅

    /// 顶部说明与实时状态
    private var headerBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(LinearGradient(
                            colors: [Color.indigo, Color.purple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                    Image(systemName: "grid")
                        .font(.title2)
                        .foregroundStyle(.white)
                }
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Magnetic Grid Lab")
                        .font(.headline)
                    Text("拖拽卡片 · 磁吸对齐 · 弹簧回弹")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(spacing: 8) {
                Image(systemName: core.isDragActive ? "hand.point.up.left.fill" : "checkmark.circle.fill")
                    .foregroundStyle(core.isDragActive ? Color.orange : Color.green)
                Text(core.statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color.indigo.opacity(0.10), Color.purple.opacity(0.04)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.indigo.opacity(0.18), lineWidth: 1)
        )
    }

    // MARK: - 磁吸舞台

    /// 网格舞台外层容器
    private var magneticStageCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("磁吸画布", systemImage: "square.grid.3x3")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(core.gridCols) × \(core.gridRows)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geometry in
                let metrics = stageMetrics(width: geometry.size.width)
                ZStack(alignment: .topLeading) {
                    gridBackground(cell: metrics.cell, spacing: core.spacing)
                    if core.isDragActive {
                        snapPreview(cell: metrics.cell, spacing: core.spacing)
                    }
                    ForEach(core.cards) { card in
                        MagneticGridCardCell(
                            card: card,
                            core: core,
                            cellWidth: metrics.cell,
                            cellHeight: metrics.cell,
                            spacing: core.spacing
                        )
                        .frame(
                            width: cardWidth(card: card, cell: metrics.cell, spacing: core.spacing),
                            height: cardHeight(card: card, cell: metrics.cell, spacing: core.spacing)
                        )
                        .offset(
                            x: xOffset(col: card.col, cell: metrics.cell, spacing: core.spacing),
                            y: yOffset(row: card.row, cell: metrics.cell, spacing: core.spacing)
                        )
                    }
                }
                .frame(
                    width: geometry.size.width,
                    height: stageMetrics(width: geometry.size.width).height,
                    alignment: .topLeading
                )
                .clipped()
                .onAppear {
                    stageWidth = geometry.size.width
                }
                .onChange(of: geometry.size.width) { newWidth in
                    stageWidth = newWidth
                }
            }
            .frame(height: stageMetrics(width: stageWidth).height)

            Text("提示：长按卡片拖动到目标格，松手会自动吸附并回弹")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    /// 根据可用宽度计算单元格尺寸与画布高度
    private func stageMetrics(width: CGFloat) -> (cell: CGFloat, height: CGFloat) {
        let safeWidth = max(80, width)
        let totalSpacing = core.spacing * CGFloat(core.gridCols - 1)
        let cell = max(24, (safeWidth - totalSpacing) / CGFloat(core.gridCols))
        let height = CGFloat(core.gridRows) * cell + core.spacing * CGFloat(core.gridRows - 1)
        return (cell, height)
    }

    /// 卡片宽度（含跨列与间隙）
    private func cardWidth(card: MagneticGridCard, cell: CGFloat, spacing: CGFloat) -> CGFloat {
        let span = CGFloat(card.size.widthSpan)
        return cell * span + spacing * (span - 1)
    }

    /// 卡片高度（含跨行与间隙）
    private func cardHeight(card: MagneticGridCard, cell: CGFloat, spacing: CGFloat) -> CGFloat {
        let span = CGFloat(card.size.heightSpan)
        return cell * span + spacing * (span - 1)
    }

    /// 列坐标转 X 偏移
    private func xOffset(col: Int, cell: CGFloat, spacing: CGFloat) -> CGFloat {
        CGFloat(col) * (cell + spacing)
    }

    /// 行坐标转 Y 偏移
    private func yOffset(row: Int, cell: CGFloat, spacing: CGFloat) -> CGFloat {
        CGFloat(row) * (cell + spacing)
    }

    /// 网格底纹
    private func gridBackground(cell: CGFloat, spacing: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<core.gridCols, id: \.self) { column in
                ForEach(0..<core.gridRows, id: \.self) { row in
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.secondary.opacity(0.07))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.secondary.opacity(0.16), lineWidth: 1)
                        )
                        .frame(width: cell, height: cell)
                        .offset(
                            x: xOffset(col: column, cell: cell, spacing: spacing),
                            y: yOffset(row: row, cell: cell, spacing: spacing)
                        )
                }
            }
        }
    }

    /// 拖动时的磁吸落点预览（虚线高亮框）
    private func snapPreview(cell: CGFloat, spacing: CGFloat) -> some View {
        let spanW = core.selectedCard?.size.widthSpan ?? 1
        let spanH = core.selectedCard?.size.heightSpan ?? 1
        let width = cell * CGFloat(spanW) + spacing * CGFloat(spanW - 1)
        let height = cell * CGFloat(spanH) + spacing * CGFloat(spanH - 1)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.green.opacity(0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.green, style: StrokeStyle(lineWidth: 2, lineDash: [6, 4]))
                )
                .frame(width: width, height: height)
                .offset(
                    x: xOffset(col: core.dragPreviewCol, cell: cell, spacing: spacing),
                    y: yOffset(row: core.dragPreviewRow, cell: cell, spacing: spacing)
                )
        }
        .allowsHitTesting(false)
    }

    // MARK: - 网格配置

    /// 行列数与间距调节
    private var gridConfigSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("网格配置", systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.semibold))

            HStack(spacing: 16) {
                VStack(spacing: 6) {
                    Text("列数").font(.caption).foregroundStyle(.secondary)
                    Text("\(core.gridCols)").font(.title3.weight(.bold).monospacedDigit())
                }
                Stepper("", value: Binding(
                    get: { core.gridCols },
                    set: { core.setGridCols($0) }
                ), in: 2...10)
                .labelsHidden()
                .frame(maxWidth: 90)

                Divider().frame(height: 36)

                VStack(spacing: 6) {
                    Text("行数").font(.caption).foregroundStyle(.secondary)
                    Text("\(core.gridRows)").font(.title3.weight(.bold).monospacedDigit())
                }
                Stepper("", value: Binding(
                    get: { core.gridRows },
                    set: { core.setGridRows($0) }
                ), in: 2...10)
                .labelsHidden()
                .frame(maxWidth: 90)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("单元格间距").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(core.spacing)) pt")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { Double(core.spacing) },
                    set: { core.setSpacing(CGFloat($0)) }
                ), in: 6...28, step: 1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    // MARK: - 选中卡片编辑

    /// 编辑当前选中卡片的标题
    private var selectedCardEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("选中卡片", systemImage: "hand.tap")
                .font(.subheadline.weight(.semibold))

            if let selected = core.selectedCard {
                HStack(spacing: 10) {
                    Circle()
                        .fill(magneticColor(selected.color))
                        .frame(width: 16, height: 16)
                    TextField("卡片标题", text: Binding(
                        get: { selected.title },
                        set: { core.setCardTitle(id: selected.id, title: $0) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    Spacer()
                }
                Text("\(selected.size.label) · \(selected.positionText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("点击画布中的卡片或下方列表项来选中")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    // MARK: - 卡片管理列表

    /// 卡片列表：配色、尺寸、删除
    private var cardManagementSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("卡片管理", systemImage: "rectangle.on.rectangle")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(core.cards.count) 张")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if core.cards.isEmpty {
                Text("还没有卡片，点击右上角 + 新增")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                ForEach(core.cards) { card in
                    cardRow(card)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    /// 单张卡片管理行
    private func cardRow(_ card: MagneticGridCard) -> some View {
        let isSelected = core.selectedCardID == card.id
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Circle()
                    .fill(magneticColor(card.color))
                    .frame(width: 14, height: 14)
                Text(card.title)
                    .font(.subheadline.weight(isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.indigo : Color.primary)
                Spacer()
                Text(card.positionText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Button {
                    core.removeCard(id: card.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("删除 \(card.title)")
            }
            .contentShape(Rectangle())
            .onTapGesture {
                core.selectCard(id: card.id)
            }

            HStack(spacing: 10) {
                ForEach(MagneticGridColor.allCases) { color in
                    Button {
                        core.setCardColor(id: card.id, color: color)
                    } label: {
                        Circle()
                            .fill(magneticColor(color))
                            .frame(width: 20, height: 20)
                            .overlay(
                                Circle()
                                    .stroke(
                                        card.colorRaw == color.rawValue ? Color.primary : Color.clear,
                                        lineWidth: 2
                                    )
                            )
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("配色 \(color.label)")
                }

                Spacer()

                Button {
                    core.cycleSize(id: card.id)
                } label: {
                    Label(card.size.label, systemImage: "square.resize")
                        .font(.caption2)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(10)
        .background(isSelected ? Color.indigo.opacity(0.08) : Color(.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 统计

    /// 布局统计信息
    private var statisticsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("布局统计", systemImage: "chart.bar.fill")
                .font(.subheadline.weight(.semibold))

            HStack(spacing: 12) {
                statTile(title: "卡片数", value: "\(core.cards.count)", color: .indigo)
                statTile(title: "单元格", value: "\(core.totalCells)", color: .teal)
                statTile(title: "已占用", value: "\(core.occupiedCells)", color: .orange)
                statTile(title: "吸附次数", value: "\(core.snapCount)", color: .purple)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("填充率").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.0f%%", core.fillRate * 100))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: core.fillRate)
                    .tint(.indigo)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    /// 统计小卡片
    private func statTile(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - 操作区

    /// 新增 / 重置 / 清空 / 导出操作
    private var actionSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    core.addCard()
                } label: {
                    Label("新增卡片", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    core.resetLayout()
                } label: {
                    Label("重置布局", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            HStack(spacing: 10) {
                Button {
                    showClearConfirm = true
                } label: {
                    Label("清空卡片", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .disabled(core.cards.isEmpty)

                Button {
                    core.generateExportJSON()
                    showExportSheet = true
                } label: {
                    Label("导出 JSON", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - 导出面板

    /// JSON 导出面板
    private var exportSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("当前布局已序列化为 JSON，可分享或复制保存。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ScrollView {
                    Text(core.exportedJSON)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(12)
                .background(Color(.tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))

                ShareLink(item: core.exportedJSON) {
                    Label("分享 / 复制 JSON", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(16)
            .navigationTitle("导出布局")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        showExportSheet = false
                    }
                }
            }
        }
    }

    // MARK: - 工具

    /// 将核心层的 RGB 分量转换为 SwiftUI.Color
    private func magneticColor(_ color: MagneticGridColor) -> Color {
        Color(
            red: color.redComponent,
            green: color.greenComponent,
            blue: color.blueComponent
        )
    }
}

// MARK: - 单张可拖拽卡片

/// 单张磁吸卡片：处理 DragGesture、跟手位移、磁吸预览与弹簧回弹
struct MagneticGridCardCell: View {
    let card: MagneticGridCard
    let core: MagneticGridCore
    let cellWidth: CGFloat
    let cellHeight: CGFloat
    let spacing: CGFloat

    @State private var dragOffset: CGSize = .zero
    @State private var isDragging = false

    private var tint: Color {
        Color(
            red: card.color.redComponent,
            green: card.color.greenComponent,
            blue: card.color.blueComponent
        )
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(
                    LinearGradient(
                        colors: [tint, tint.opacity(0.72)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            VStack(spacing: 4) {
                Image(systemName: isDragging ? "hand.point.up.left.fill" : "square.grid.2x2.fill")
                    .font(.title3)
                Text(card.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(card.size.label) · \(card.col + 1),\(card.row + 1)")
                    .font(.caption2)
                    .opacity(0.85)
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(6)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.white.opacity(isDragging ? 0.75 : 0.28), lineWidth: isDragging ? 2 : 1)
        )
        .shadow(
            color: tint.opacity(isDragging ? 0.5 : 0.3),
            radius: isDragging ? 14 : 5,
            x: 0,
            y: isDragging ? 8 : 3
        )
        .scaleEffect(isDragging ? 1.06 : 1.0)
        .offset(dragOffset)
        .zIndex(isDragging ? 100 : 0)
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .gesture(
            DragGesture(minimumDistance: 3)
                .onChanged { value in
                    if !isDragging {
                        isDragging = true
                        core.beginDrag(cardID: card.id)
                    }
                    dragOffset = value.translation
                    core.updateDragPreview(
                        for: card,
                        translation: value.translation,
                        cellWidth: cellWidth,
                        cellHeight: cellHeight,
                        spacing: spacing
                    )
                }
                .onEnded { value in
                    let target = core.snapTarget(
                        for: card,
                        translation: value.translation,
                        cellWidth: cellWidth,
                        cellHeight: cellHeight,
                        spacing: spacing
                    )
                    isDragging = false
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.68)) {
                        core.moveCard(id: card.id, toCol: target.col, toRow: target.row)
                        dragOffset = .zero
                    }
                    core.endDrag(snappedTo: target)
                }
        )
    }
}
