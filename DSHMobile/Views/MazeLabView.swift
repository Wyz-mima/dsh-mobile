//
//  MazeLabView.swift
//  DSHMobile — MazeLab 迷宫生成算法可视化
//
//  独立可运行的视图：Canvas 自绘迷宫 + 生成动画控制 + 算法说明 + 寻路 + 统计对比 + 图片导出。
//  兼容 Swift 5.9 / iOS 17+ / Xcode 16.4（iPhoneOS18.5 SDK）。
//
import SwiftUI
import Foundation
import UIKit
import CoreGraphics

struct MazeLabView: View {
    @StateObject private var store = MazeLabStore()
    @State private var showExport = false
    @State private var exportedImage: UIImage?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                mazeCanvasSection
                playbackSection
                algorithmSection
                gridAndPickSection
                pathfindingSection
                statsSection
                comparisonSection
            }
            .padding(16)
        }
        .background(Color(uiColor: UIColor.systemGroupedBackground))
        .sheet(isPresented: $showExport) { exportSheet }
    }

    // MARK: - 迷宫画布

    private var mazeCanvasSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("迷宫画布").font(.headline)
                Spacer()
                Text(phaseText).font(.caption).foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(MazeLabPalette.canvasBG)
                    Canvas { context, size in
                        drawMaze(in: context, size: size)
                    }
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            let cell = cellSize(for: geo.size)
                            let origin = mazeOrigin(size: geo.size, cell: cell)
                            let col = Int((location.x - origin.x) / cell)
                            let row = Int((location.y - origin.y) / cell)
                            guard row >= 0, row < store.gridSize, col >= 0, col < store.gridSize else { return }
                            store.tapCell(row: row, col: col)
                        }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 1)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            legendRow
            if let message = store.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }
        }
    }

    private var legendRow: some View {
        HStack(spacing: 14) {
            legendDot(color: MazeLabPalette.start, title: "起点")
            legendDot(color: MazeLabPalette.end, title: "终点")
            legendDot(color: MazeLabPalette.visited, title: "已访问")
            legendDot(color: MazeLabPalette.path, title: "路径")
            Spacer()
            Button { exportTapped() } label: {
                Label("导出图片", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
            .font(.caption)
        }
    }

    private func legendDot(color: Color, title: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
    }

    // 一次性构建墙体 Path，只 stroke 一次，避免逐段描边带来的性能开销。
    private func drawMaze(in context: GraphicsContext, size: CGSize) {
        let n = store.gridSize
        let cell = cellSize(for: size)
        guard cell > 0, store.cells.count == n * n else { return }
        let origin = mazeOrigin(size: size, cell: cell)
        let board = CGRect(x: origin.x, y: origin.y, width: cell * CGFloat(n), height: cell * CGFloat(n))
        context.fill(Path(roundedRect: board, cornerRadius: 2), with: .color(MazeLabPalette.passage))

        if let result = store.pathResult {
            for p in result.visitedOrder.prefix(store.revealedVisitCount) {
                let rect = cellRect(p, origin: origin, cell: cell, inset: 2)
                context.fill(Path(rect), with: .color(MazeLabPalette.visited.opacity(0.55)))
            }
            for p in result.path.prefix(store.revealedPathCount) {
                let rect = cellRect(p, origin: origin, cell: cell, inset: 3)
                context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(MazeLabPalette.path))
            }
        }

        var walls = Path()
        for row in 0..<n {
            for col in 0..<n {
                let m = store.cells[row * n + col]
                let x = origin.x + CGFloat(col) * cell
                let y = origin.y + CGFloat(row) * cell
                if m.top {
                    walls.move(to: CGPoint(x: x, y: y)); walls.addLine(to: CGPoint(x: x + cell, y: y))
                }
                if m.left {
                    walls.move(to: CGPoint(x: x, y: y)); walls.addLine(to: CGPoint(x: x, y: y + cell))
                }
                if row == n - 1 && m.bottom {
                    walls.move(to: CGPoint(x: x, y: y + cell)); walls.addLine(to: CGPoint(x: x + cell, y: y + cell))
                }
                if col == n - 1 && m.right {
                    walls.move(to: CGPoint(x: x + cell, y: y)); walls.addLine(to: CGPoint(x: x + cell, y: y + cell))
                }
            }
        }
        context.stroke(walls, with: .color(MazeLabPalette.wall), lineWidth: max(1, cell * 0.09))

        let startRect = cellRect(store.start, origin: origin, cell: cell, inset: cell * 0.22)
        let endRect = cellRect(store.end, origin: origin, cell: cell, inset: cell * 0.22)
        context.fill(Path(ellipseIn: startRect), with: .color(MazeLabPalette.start))
        context.fill(Path(ellipseIn: endRect), with: .color(MazeLabPalette.end))
    }

    private func cellSize(for size: CGSize) -> CGFloat {
        min(size.width, size.height) / CGFloat(store.gridSize)
    }

    private func mazeOrigin(size: CGSize, cell: CGFloat) -> CGPoint {
        let used = cell * CGFloat(store.gridSize)
        return CGPoint(x: (size.width - used) / 2, y: (size.height - used) / 2)
    }

    private func cellRect(_ p: MazeLabCoord, origin: CGPoint, cell: CGFloat, inset: CGFloat) -> CGRect {
        CGRect(x: origin.x + CGFloat(p.col) * cell + inset,
               y: origin.y + CGFloat(p.row) * cell + inset,
               width: cell - inset * 2,
               height: cell - inset * 2)
    }

    private var phaseText: String {
        switch store.phase {
        case .idle: return "待生成"
        case .generating: return "生成中 \(store.appliedStepCount)/\(store.steps.count)"
        case .ready: return "生成完成"
        case .searching: return "寻路中"
        case .done: return "演示完成"
        }
    }

    // MARK: - 播放控制

    private var playbackSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("生成动画").font(.headline)
            HStack(spacing: 8) {
                Button { store.generate() } label: { Label("生成", systemImage: "wand.and.stars") }
                Button { store.togglePlay() } label: {
                    Label(store.isPlaying ? "暂停" : "播放", systemImage: store.isPlaying ? "pause.fill" : "play.fill")
                }
                Button { store.stepOnce() } label: { Label("单步", systemImage: "forward.frame") }
                Button { store.reset() } label: { Label("重置", systemImage: "arrow.counterclockwise") }
            }
            .buttonStyle(.borderedProminent)
            .font(.caption)
            HStack {
                Text("速度").font(.caption).foregroundStyle(.secondary)
                Slider(value: $store.speed, in: 1...160)
                Text("\(Int(store.speed)) 步/秒").font(.caption.monospacedDigit())
            }
            ProgressView(value: Double(store.appliedStepCount), total: Double(max(1, store.steps.count)))
            Text("已打通 \(store.appliedStepCount) / \(store.steps.count) 步")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color(uiColor: UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 算法说明

    private var algorithmSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("生成算法").font(.headline)
            Picker("生成算法", selection: $store.algorithm) {
                ForEach(MazeLabAlgorithm.allCases) { algo in
                    Text(algo.displayName).tag(algo)
                }
            }
            .pickerStyle(.segmented)
            Text(store.algorithm.intro)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(minHeight: 48, alignment: .top)
        }
        .padding(12)
        .background(Color(uiColor: UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 网格尺寸与起终点

    private var gridAndPickSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("网格与起终点").font(.headline)
            Picker("网格尺寸", selection: Binding(
                get: { store.gridSize },
                set: { store.setGridSize($0) }
            )) {
                ForEach([10, 15, 20], id: \.self) { size in
                    Text("\(size)×\(size)").tag(size)
                }
            }
            .pickerStyle(.segmented)
            Picker("点击设置", selection: $store.pickMode) {
                ForEach(MazeLabPickMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            Text("选择「设起点」或「设终点」后，点击画布上的格子即可放置标记。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color(uiColor: UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 寻路

    private var pathfindingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("寻路演示").font(.headline)
            Picker("寻路算法", selection: $store.pathAlgorithm) {
                ForEach(MazeLabPathAlgorithm.allCases) { algo in
                    Text(algo.displayName).tag(algo)
                }
            }
            .pickerStyle(.segmented)
            Text(store.pathAlgorithm.intro)
                .font(.caption).foregroundStyle(.secondary)
            Button { store.runPathfinding() } label: {
                Label("开始寻路", systemImage: "map")
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.phase != .ready)
            Text("访问节点 \(store.visitedCount) · 路径长度 \(store.pathLength)")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color(uiColor: UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 统计面板

    private var statsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("统计面板").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                statTile("当前算法", store.algorithm.displayName)
                statTile("步数", "\(store.appliedStepCount)/\(store.steps.count)")
                statTile("生成耗时", String(format: "%.4f s", store.generationSeconds))
                statTile("墙数", "\(store.wallCount)")
                statTile("路径长度", "\(store.pathLength)")
                statTile("访问节点", "\(store.visitedCount)")
            }
        }
        .padding(12)
        .background(Color(uiColor: UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private func statTile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(uiColor: UIColor.systemBackground), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - 算法对比表

    private var comparisonSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("算法对比 \(store.gridSize)×\(store.gridSize)").font(.headline)
                Spacer()
                Button { store.runComparison() } label: { Label("运行对比", systemImage: "chart.bar") }
                    .buttonStyle(.bordered)
                    .font(.caption)
            }
            if store.comparison.isEmpty {
                Text("点击「运行对比」生成四种算法在当前尺寸下的步数与耗时对照。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text("算法").frame(maxWidth: .infinity, alignment: .leading)
                        Text("步数").frame(width: 70, alignment: .trailing)
                        Text("耗时").frame(width: 86, alignment: .trailing)
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Divider()
                    ForEach(store.comparison) { row in
                        HStack {
                            Text(row.algorithm.displayName).frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(row.stepCount)").frame(width: 70, alignment: .trailing)
                            Text(String(format: "%.4f s", row.seconds)).frame(width: 86, alignment: .trailing)
                        }
                        .font(.caption.monospacedDigit())
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .padding(12)
        .background(Color(uiColor: UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 导出

    private func exportTapped() {
        exportedImage = mazeLabRenderImage(store: store)
        showExport = true
    }

    private var exportSheet: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let image = exportedImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    Button {
                        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                        showExport = false
                    } label: {
                        Label("保存到相册", systemImage: "photo")
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Text("暂无图像").foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("导出迷宫")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showExport = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - 图片导出（@MainActor）

@MainActor
func mazeLabRenderImage(store: MazeLabStore, cell: CGFloat = 28) -> UIImage {
    let n = store.gridSize
    let side = cell * CGFloat(n) + 2
    let size = CGSize(width: side, height: side)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 2
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: size, format: format)
    let snapshot = store.cells
    let result = store.pathResult
    let rv = store.revealedVisitCount
    let rp = store.revealedPathCount
    let es = store.start
    let ee = store.end
    return renderer.image { ctx in
        let c = ctx.cgContext
        func rect(_ p: MazeLabCoord, _ inset: CGFloat) -> CGRect {
            CGRect(x: 1 + CGFloat(p.col) * cell + inset,
                   y: 1 + CGFloat(p.row) * cell + inset,
                   width: cell - inset * 2, height: cell - inset * 2)
        }
        MazeLabPalette.canvasBGUIColor.setFill()
        c.fill(CGRect(origin: .zero, size: size))
        MazeLabPalette.passageUIColor.setFill()
        c.fill(CGRect(x: 1, y: 1, width: side - 2, height: side - 2))
        if let r = result {
            MazeLabPalette.visitedUIColor.setFill()
            for p in r.visitedOrder.prefix(rv) { c.fill(rect(p, 2)) }
            MazeLabPalette.pathUIColor.setFill()
            for p in r.path.prefix(rp) { c.fill(rect(p, 3)) }
        }
        let walls = CGMutablePath()
        for row in 0..<n {
            for col in 0..<n {
                let m = snapshot[row * n + col]
                let x = 1 + CGFloat(col) * cell, y = 1 + CGFloat(row) * cell
                if m.top { walls.move(to: CGPoint(x: x, y: y)); walls.addLine(to: CGPoint(x: x + cell, y: y)) }
                if m.left { walls.move(to: CGPoint(x: x, y: y)); walls.addLine(to: CGPoint(x: x, y: y + cell)) }
                if row == n - 1 && m.bottom { walls.move(to: CGPoint(x: x, y: y + cell)); walls.addLine(to: CGPoint(x: x + cell, y: y + cell)) }
                if col == n - 1 && m.right { walls.move(to: CGPoint(x: x + cell, y: y)); walls.addLine(to: CGPoint(x: x + cell, y: y + cell)) }
            }
        }
        c.setStrokeColor(MazeLabPalette.wallUIColor.cgColor)
        c.setLineWidth(2)
        c.addPath(walls)
        c.strokePath()
        MazeLabPalette.startUIColor.setFill()
        c.fillEllipse(in: rect(es, 2))
        MazeLabPalette.endUIColor.setFill()
        c.fillEllipse(in: rect(ee, 2))
    }
}

// MARK: - 预览

struct MazeLabView_Previews: PreviewProvider {
    static var previews: some View {
        MazeLabView()
    }
}
