import SwiftUI

struct WidgetLayoutLabView: View {
    @StateObject private var core = WidgetLayoutLabCore()
    @State private var captionDraft: String = ""
    @State private var titleDraft: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    sizePicker
                    previewPanel
                    palettePanel
                    selectionPanel
                    themePanel
                    exportPanel
                }
                .padding(16)
            }
            .navigationTitle("小组件布局预览器")
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(.systemGroupedBackground))
            .onAppear {
                titleDraft = core.configuration.title
                syncDrafts()
                core.regenerateExportJSON()
            }
        }
    }

    // MARK: 尺寸切换
    private var sizePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("小组件尺寸").font(.headline)
            Picker("尺寸", selection: Binding(
                get: { core.configuration.size },
                set: { core.setSize($0) }
            )) {
                ForEach(WidgetLayoutLabSize.allCases) { s in
                    Text(s.label + " · " + s.deviceSizeLabel).tag(s)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 实时预览网格
    private var previewPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("实时预览").font(.headline)
                Spacer()
                Text(core.configuration.title)
                    .font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            GeometryReader { geo in
                let size = core.configuration.size
                let cols = size.columns
                let rows = size.rows
                let gap: CGFloat = 8
                let w = max(0, geo.size.width)
                let h = max(0, geo.size.height)
                let cellW = max(0, (w - gap * CGFloat(cols - 1)) / CGFloat(cols))
                let cellH = max(0, (h - gap * CGFloat(rows - 1)) / CGFloat(rows))
                ZStack {
                    ForEach(0..<size.slotCount, id: \.self) { slot in
                        let col = slot % cols
                        let row = slot / cols
                        let x = CGFloat(col) * (cellW + gap) + cellW / 2
                        let y = CGFloat(row) * (cellH + gap) + cellH / 2
                        slotView(slot: slot)
                            .frame(width: cellW, height: cellH)
                            .position(x: x, y: y)
                    }
                }
            }
            .frame(height: previewHeight)
            Text(core.statusMessage)
                .font(.caption2).foregroundStyle(.secondary)
                .frame(minHeight: 30, alignment: .topLeading)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var previewHeight: CGFloat {
        switch core.configuration.size {
        case .small: return 240
        case .medium: return 190
        case .large: return 360
        }
    }

    @ViewBuilder
    private func slotView(slot: Int) -> some View {
        if let part = core.part(atSlot: slot) {
            WidgetLayoutLabCellView(
                part: part,
                accent: core.accentColor(),
                isSelected: core.selectedPartID == part.id,
                onSelect: {
                    core.selectPart(id: part.id)
                    syncDrafts()
                },
                onMove: { dragged, translation in
                    core.movePartByDrag(part: dragged, translation: translation)
                }
            )
        } else {
            Menu {
                ForEach(WidgetLayoutLabPartKind.allCases) { kind in
                    Button(kind.title) { core.addPart(kind: kind, atSlot: slot) }
                }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    VStack(spacing: 4) {
                        Image(systemName: "plus.circle").font(.title3)
                        Text("空位 \(slot + 1)").font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: 部件面板
    private var palettePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("添加数据部件").font(.headline)
            HStack(spacing: 10) {
                ForEach(WidgetLayoutLabPartKind.allCases) { kind in
                    Button {
                        core.addPart(kind: kind)
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: kind.symbolName).font(.title2)
                            Text(kind.title).font(.caption2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .foregroundStyle(core.color(for: kind))
                        .background(core.color(for: kind).opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("点击空位可精确指定安放位置；拖动卡片可向相邻格移动，目标格已有部件时自动交换。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 选中部件编辑
    private var selectionPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("选中部件").font(.headline)
                Spacer()
                if core.selectedPart != nil {
                    Button("删除", role: .destructive) {
                        core.removeSelectedPart()
                        syncDrafts()
                    }
                    .font(.caption)
                }
            }
            if let part = core.selectedPart {
                HStack {
                    Text("槽位 \(part.slot + 1)")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text(part.kind.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(core.color(for: part.kind))
                }
                TextField("部件标题", text: Binding(
                    get: { captionDraft },
                    set: { captionDraft = $0; core.renameSelected(to: $0) }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.subheadline)
            } else {
                Text("轻点预览中的部件卡片即可选中并编辑标题。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 外观与主题
    private var themePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("外观与主题").font(.headline)
            TextField("桌面名称", text: Binding(
                get: { titleDraft },
                set: { titleDraft = $0; core.setTitle($0) }
            ))
            .textFieldStyle(.roundedBorder)
            .font(.subheadline)
            HStack(spacing: 12) {
                ForEach(WidgetLayoutLabAccent.allCases) { accent in
                    Button {
                        core.setAccent(accent.rawValue)
                    } label: {
                        Circle()
                            .fill(accent.color)
                            .frame(width: 28, height: 28)
                            .overlay(Circle().stroke(Color.primary.opacity(core.accentToken == accent.rawValue ? 1 : 0), lineWidth: 2))
                            .padding(3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("主题色 \(accent.rawValue)")
                }
                Spacer()
                Button("恢复默认") {
                    core.reset()
                    titleDraft = core.configuration.title
                    syncDrafts()
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 配置导出
    private var exportPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("配置导出").font(.headline)
                Spacer()
                Button("生成 JSON") { core.regenerateExportJSON() }
                    .font(.caption)
                    .buttonStyle(.borderedProminent)
            }
            Text(core.exportJSON)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
                .padding(10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
            Text("纯本地模拟预览，未注册 WidgetKit 扩展；导出的 JSON 可供后续自定义渲染或接入使用。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 辅助
    private func syncDrafts() {
        captionDraft = core.selectedPart?.caption ?? ""
    }
}

// MARK: - 单个部件卡片（拖拽跟手 + 点选）
private struct WidgetLayoutLabCellView: View {
    let part: WidgetLayoutLabPart
    let accent: Color
    let isSelected: Bool
    let onSelect: () -> Void
    let onMove: (WidgetLayoutLabPart, CGSize) -> Void

    @State private var dragOffset: CGSize = .zero

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12)
                .fill(
                    LinearGradient(
                        colors: [accent.opacity(0.34), accent.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: 12)
                .stroke(isSelected ? accent : Color.clear, lineWidth: 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: part.kind.symbolName)
                        .font(.caption2)
                    Text(part.caption)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(accent)
                Spacer(minLength: 0)
                Text(part.kind.sampleValue)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(.primary)
            }
            .padding(8)
        }
        .contentShape(Rectangle())
        .offset(dragOffset)
        .scaleEffect(isSelected ? 1.02 : 1.0)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: dragOffset)
        .onTapGesture { onSelect() }
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in dragOffset = value.translation }
                .onEnded { value in
                    onMove(part, value.translation)
                    dragOffset = .zero
                }
        )
    }
}
