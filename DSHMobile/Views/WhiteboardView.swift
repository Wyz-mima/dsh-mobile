import Foundation
import SwiftUI
import UIKit
import CoreGraphics

/// 画布命名坐标空间：连接线拖拽用该空间换算逻辑坐标。
private let wbCanvasSpace = "InfiniteWhiteboard.Canvas"

// MARK: - 颜色工具

/// 自包含的十六进制颜色初始化，避免依赖工程内自定义类型。
extension Color {
    init(wb_hex: String) {
        let cleaned = wb_hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

// MARK: - 拖拽中的临时连线

/// 从某张便签出发、尚未落到目标便签的临时连接。
struct WhiteboardPendingConnection {
    let fromID: UUID
    let point: CGPoint
}

// MARK: - 便签卡片

/// 单张便签卡片：拖拽移动、点击编辑、右上角把手拖拽建立连接。
struct WhiteboardNoteCard: View {
    let note: WhiteboardNote
    /// 当前画布缩放比，用于把屏幕位移换算为逻辑位移。
    let scale: CGFloat
    let onTap: () -> Void
    let onMove: (CGPoint) -> Void
    let onConnectChanged: (UUID, CGPoint) -> Void
    let onConnectEnded: (UUID, CGPoint) -> Void

    @State private var dragOffset: CGSize = .zero

    private var cardWidth: CGFloat { return CGFloat(note.width) }
    private var cardHeight: CGFloat { return CGFloat(note.height) }

    /// 渲染位置 = 已保存逻辑坐标 + 本次拖拽的实时偏移。
    private var currentPosition: CGPoint {
        return CGPoint(x: CGFloat(note.x) + dragOffset.width,
                       y: CGFloat(note.y) + dragOffset.height)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            cardFace
        }
        .frame(width: cardWidth, height: cardHeight)
        .overlay(alignment: .topTrailing) {
            connectorHandle
        }
        .offset(x: currentPosition.x, y: currentPosition.y)
        .gesture(cardDrag)
        .onTapGesture {
            onTap()
        }
    }

    /// 便签正文与背景。
    private var cardFace: some View {
        ZStack(alignment: .topLeading) {
            Text(note.text.isEmpty ? "（空便签）" : note.text)
                .font(.body)
                .foregroundStyle(Color.primary)
                .lineLimit(6)
                .multilineTextAlignment(.leading)
        }
        .padding(12)
        .frame(width: cardWidth, height: cardHeight, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(wb_hex: note.color.hex))
                .shadow(color: Color.black.opacity(0.16), radius: 4, x: 1, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.gray.opacity(0.45), lineWidth: 1)
        )
    }

    /// 连线起点把手。
    private var connectorHandle: some View {
        Circle()
            .fill(Color.blue)
            .overlay(
                Circle().stroke(Color.white, lineWidth: 1.5)
            )
            .frame(width: 18, height: 18)
            .offset(x: 6, y: -6)
            .gesture(connectDrag)
    }

    /// 卡片拖拽：位移除以缩放比得到逻辑位移，结束时一次性提交。
    private var cardDrag: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                let safeScale = max(scale, 0.01)
                dragOffset = CGSize(width: value.translation.width / safeScale,
                                    height: value.translation.height / safeScale)
            }
            .onEnded { value in
                let safeScale = max(scale, 0.01)
                let target = CGPoint(x: CGFloat(note.x) + value.translation.width / safeScale,
                                     y: CGFloat(note.y) + value.translation.height / safeScale)
                onMove(target)
                dragOffset = .zero
            }
    }

    /// 从把手拖出连线：位置使用画布命名坐标空间，直接与便签逻辑坐标对齐。
    private var connectDrag: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(wbCanvasSpace))
            .onChanged { value in
                onConnectChanged(note.id, value.location)
            }
            .onEnded { value in
                onConnectEnded(note.id, value.location)
            }
    }
}

// MARK: - 编辑表单

/// 便签内容 / 配色编辑表单；由调用方传入 note 与 core。
struct WhiteboardNoteEditorView: View {
    let note: WhiteboardNote
    let core: InfiniteWhiteboardCore

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var color: WhiteboardColor

    init(note: WhiteboardNote, core: InfiniteWhiteboardCore) {
        self.note = note
        self.core = core
        _text = State(initialValue: note.text)
        _color = State(initialValue: note.color)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("便签内容") {
                    TextEditor(text: $text)
                        .frame(minHeight: 130)
                }
                Section("背景颜色") {
                    Picker("颜色", selection: $color) {
                        ForEach(WhiteboardColor.allCases) { item in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Color(wb_hex: item.hex))
                                    .frame(width: 14, height: 14)
                                Text(item.displayName)
                            }
                            .tag(item)
                        }
                    }
                }
                Section {
                    Button(role: .destructive) {
                        core.deleteNote(id: note.id)
                        dismiss()
                    } label: {
                        Label("删除此便签", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("编辑便签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        core.updateNote(id: note.id, text: text, color: color)
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - 主视图

/// 无限白板入口，可无参初始化：WhiteboardView()。
struct WhiteboardView: View {
    @StateObject private var core = InfiniteWhiteboardCore()

    /// 画布平移量（屏幕点）。
    @State private var pan: CGSize = .zero
    /// 一次拖拽开始时的平移基准。
    @State private var panStart: CGSize = .zero
    /// 画布缩放比。
    @State private var scale: CGFloat = 1.0
    /// 一次缩放开始时的缩放基准。
    @State private var scaleStart: CGFloat = 1.0
    /// 可视区域尺寸，用于计算新增便签的落点。
    @State private var viewportSize: CGSize = .zero

    @State private var editorNote: WhiteboardNote? = nil
    @State private var pendingConnection: WhiteboardPendingConnection? = nil
    @State private var showingExport = false
    @State private var showClearConfirm = false

    /// 逻辑画布边长与中心偏移；网格与连线层围绕逻辑原点铺开。
    private let canvasExtent: CGFloat = 4000
    private let canvasHalf: CGFloat = 2000

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ZStack {
                    canvasContent
                    if core.noteCount() == 0 {
                        emptyHint
                    }
                }
                .clipped()
                .contentShape(Rectangle())
                .gesture(panGesture)
                .simultaneousGesture(magnifyGesture)
                .onChange(of: geo.size, initial: true) { _, newSize in
                    viewportSize = newSize
                }
            }
            .navigationTitle("无限白板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                topToolbar
            }
            .sheet(item: $editorNote) { note in
                WhiteboardNoteEditorView(note: note, core: core)
            }
            .sheet(isPresented: $showingExport) {
                exportSheet
            }
            .alert("清空白板", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    core.clearAll()
                }
            } message: {
                Text("将删除全部便签与连线，此操作不可撤销。")
            }
        }
    }

    // MARK: 画布内容

    /// 可平移缩放的逻辑画布：网格 + 连线 + 便签。
    private var canvasContent: some View {
        ZStack(alignment: .topLeading) {
            gridLayer
            connectionLayer
            ForEach(core.store.notes) { note in
                noteCard(note)
            }
        }
        .frame(width: canvasExtent, height: canvasExtent)
        .scaleEffect(scale, anchor: .topLeading)
        .offset(pan)
        .coordinateSpace(name: wbCanvasSpace)
    }

    /// 逻辑网格背景；Canvas 内只绘制路径，不绘制文字。
    private var gridLayer: some View {
        Canvas { context, size in
            var ctx = context
            ctx.translateBy(x: canvasHalf, y: canvasHalf)
            let spacing: CGFloat = 40
            var path = Path()
            var x: CGFloat = -canvasHalf
            while x <= canvasHalf {
                path.move(to: CGPoint(x: x, y: -canvasHalf))
                path.addLine(to: CGPoint(x: x, y: canvasHalf))
                x += spacing
            }
            var y: CGFloat = -canvasHalf
            while y <= canvasHalf {
                path.move(to: CGPoint(x: -canvasHalf, y: y))
                path.addLine(to: CGPoint(x: canvasHalf, y: y))
                y += spacing
            }
            ctx.stroke(path,
                       with: .color(Color.gray.opacity(0.20)),
                       style: StrokeStyle(lineWidth: 1))
        }
        .frame(width: canvasExtent, height: canvasExtent)
        .offset(x: -canvasHalf, y: -canvasHalf)
        .allowsHitTesting(false)
    }

    /// 连线层：Canvas 绘制直线与箭头，临时连线用虚线表示。
    private var connectionLayer: some View {
        Canvas { context, size in
            var ctx = context
            ctx.translateBy(x: canvasHalf, y: canvasHalf)
            for conn in core.store.connections {
                guard let from = core.note(with: conn.fromID),
                      let to = core.note(with: conn.toID) else { continue }
                drawArrow(&ctx, from: from.center, to: to.center, dashed: false)
            }
            if let pending = pendingConnection,
               let from = core.note(with: pending.fromID) {
                drawArrow(&ctx, from: from.center, to: pending.point, dashed: true)
            }
        }
        .frame(width: canvasExtent, height: canvasExtent)
        .offset(x: -canvasHalf, y: -canvasHalf)
        .allowsHitTesting(false)
    }

    /// 绘制带箭头的连线；端点在目标中心前留出空间，避免箭头压住卡片。
    private func drawArrow(_ ctx: inout GraphicsContext,
                           from: CGPoint,
                           to: CGPoint,
                           dashed: Bool) {
        let dx = to.x - from.x
        let dy = to.y - from.y
        let length = sqrt(dx * dx + dy * dy)
        guard length > 2 else { return }

        let ux = dx / length
        let uy = dy / length
        let stop = max(length - 54, 0)
        let end = CGPoint(x: from.x + ux * stop, y: from.y + uy * stop)
        let lineColor = Color.blue.opacity(dashed ? 0.55 : 0.9)

        var body = Path()
        body.move(to: from)
        body.addLine(to: end)
        ctx.stroke(body,
                   with: .color(lineColor),
                   style: StrokeStyle(lineWidth: 2, dash: dashed ? [6, 4] : []))

        let angle: CGFloat = 0.5
        let ca = cos(angle)
        let sa = sin(angle)
        let r1x = ux * ca - uy * sa
        let r1y = ux * sa + uy * ca
        let r2x = ux * ca + uy * sa
        let r2y = -ux * sa + uy * ca
        let headLength: CGFloat = 12
        let p1 = CGPoint(x: end.x - r1x * headLength, y: end.y - r1y * headLength)
        let p2 = CGPoint(x: end.x - r2x * headLength, y: end.y - r2y * headLength)
        var head = Path()
        head.move(to: p1)
        head.addLine(to: end)
        head.addLine(to: p2)
        ctx.stroke(head,
                   with: .color(lineColor),
                   style: StrokeStyle(lineWidth: 2))
    }

    /// 构造单张便签卡片视图，集中处理编辑与连线回调。
    private func noteCard(_ note: WhiteboardNote) -> some View {
        return WhiteboardNoteCard(
            note: note,
            scale: scale,
            onTap: {
                editorNote = note
            },
            onMove: { point in
                core.moveNote(id: note.id, to: point)
            },
            onConnectChanged: { fromID, point in
                pendingConnection = WhiteboardPendingConnection(fromID: fromID, point: point)
            },
            onConnectEnded: { fromID, point in
                pendingConnection = nil
                guard let target = core.note(at: point), target.id != fromID else { return }
                core.addConnection(from: fromID, to: target.id)
            }
        )
    }

    // MARK: 手势

    /// 单指拖动平移画布。
    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                pan = CGSize(width: panStart.width + value.translation.width,
                             height: panStart.height + value.translation.height)
            }
            .onEnded { value in
                panStart = pan
            }
    }

    /// 双指捏合缩放画布，限制在 0.4 ~ 2.6 倍。
    private var magnifyGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let raw = scaleStart * value
                scale = min(max(raw, 0.4), 2.6)
            }
            .onEnded { value in
                scaleStart = scale
            }
    }

    // MARK: 工具栏

    private var topToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            Button {
                addNoteAtViewportCenter()
            } label: {
                Image(systemName: "note.text.badge.plus")
            }
            Button {
                core.autoLayout()
            } label: {
                Image(systemName: "grid")
            }
            Menu {
                Button("复位视图", systemImage: "arrow.counterclockwise") {
                    resetView()
                }
                Button("导出 JSON", systemImage: "square.and.arrow.up") {
                    showingExport = true
                }
                Divider()
                Button(role: .destructive) {
                    showClearConfirm = true
                } label: {
                    Label("清空白板", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }

    /// 在当前可视区域中心新增一张便签并立即进入编辑。
    private func addNoteAtViewportCenter() {
        let centerX = viewportSize.width / 2.0
        let centerY = viewportSize.height / 2.0
        let safeScale = max(scale, 0.01)
        let logicalX = (centerX - pan.width) / safeScale - 86
        let logicalY = (centerY - pan.height) / safeScale - 62
        let id = core.addNote(text: "", x: Double(logicalX), y: Double(logicalY), color: .yellow)
        if let created = core.note(with: id) {
            editorNote = created
        }
    }

    /// 复位平移与缩放。
    private func resetView() {
        pan = .zero
        panStart = .zero
        scale = 1.0
        scaleStart = 1.0
    }

    // MARK: 占位与导出

    /// 空白板提示。
    private var emptyHint: some View {
        VStack(spacing: 10) {
            Image(systemName: "rectangle.on.rectangle.angled")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text("白板还是空的")
                .font(.headline)
            Text("点右上角 + 添加便签；拖卡片右上角的蓝色圆点可连接其他便签")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.white.opacity(0.88))
        )
        .padding()
        .allowsHitTesting(false)
    }

    /// JSON 导出面板：展示格式化文本并支持复制到剪贴板。
    private var exportSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextEditor(text: .constant(core.exportJSONString()))
                    .font(.caption)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.gray.opacity(0.35), lineWidth: 1)
                    )
                HStack(spacing: 12) {
                    Button {
                        UIPasteboard.general.string = core.exportJSONString()
                    } label: {
                        Label("复制 JSON", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.borderedProminent)

                    Button("完成") {
                        showingExport = false
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
            .navigationTitle("导出 JSON")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
