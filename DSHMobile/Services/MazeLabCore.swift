//
//  MazeLabCore.swift — DSHMobile / MazeLab 迷宫生成算法可视化
//  Swift 5.9 / iOS 17+ / Xcode 16.4（iPhoneOS18.5 SDK）。仅 SwiftUI / Foundation / UIKit / CoreGraphics / Combine。
//
import Foundation
import SwiftUI
import UIKit
import CoreGraphics
import Combine
// MARK: - 模型
struct MazeLabCoord: Hashable { let row: Int; let col: Int }
struct MazeLabCell { var top = true, right = true, bottom = true, left = true }
struct MazeLabStep { let a: MazeLabCoord; let b: MazeLabCoord; let carve: Bool }
struct MazeLabPathResult { let visitedOrder: [MazeLabCoord]; let path: [MazeLabCoord]; let success: Bool }
struct MazeLabComparisonRow: Identifiable { let id: String; let algorithm: MazeLabAlgorithm; let stepCount: Int; let seconds: Double }
enum MazeLabAlgorithm: String, CaseIterable, Identifiable, Hashable {
    case dfs, kruskal, prim, division
    var id: String { rawValue }
    var startsOpen: Bool { self == .division }
    var displayName: String {
        self == .dfs ? "DFS 回溯" : self == .kruskal ? "Kruskal" : self == .prim ? "Prim" : "递归分割"
    }
    var intro: String {
        switch self {
        case .dfs: return "从随机格子沿未访问方向深入，无路可走时回退。栈式深度优先搜索生成绵长曲折的单一通道。"
        case .kruskal: return "将所有相邻边打乱，用并查集合并不同集合的两端并打通墙，最终得到一棵最小生成树。"
        case .prim: return "从一格开始维护边界边，每次随机挑一条通往未访问格子的边打通，像生长一样向外扩张。"
        default: return "从完全开放的场地开始，递归用一道带缺口的墙把房间一分为二，直到无法再分割。"
        }
    }
}
enum MazeLabPathAlgorithm: String, CaseIterable, Identifiable, Hashable {
    case bfs, astar
    var id: String { rawValue }
    var displayName: String { self == .bfs ? "BFS 广度优先" : "A* 启发式" }
    var intro: String { self == .bfs ? "按层扩散访问相邻格子，首次到达终点即最短路径。" : "用 f = g + 曼哈顿距离排序待访问格子，优先探索靠近终点的方向，仍保证最短。" }
}
enum MazeLabPickMode: String, CaseIterable, Identifiable, Hashable {
    case start, end
    var id: String { rawValue }
    var displayName: String { self == .start ? "设起点" : "设终点" }
}
enum MazeLabPhase: Equatable { case idle, generating, ready, searching, done }
enum MazeLabPalette {
    static let canvasBGUIColor = UIColor(red: 0.07, green: 0.09, blue: 0.14, alpha: 1)
    static let passageUIColor = UIColor(red: 0.95, green: 0.96, blue: 0.99, alpha: 1)
    static let wallUIColor = UIColor(red: 0.13, green: 0.17, blue: 0.26, alpha: 1)
    static let visitedUIColor = UIColor(red: 0.30, green: 0.78, blue: 0.95, alpha: 1)
    static let pathUIColor = UIColor(red: 1.00, green: 0.62, blue: 0.20, alpha: 1)
    static let startUIColor = UIColor(red: 0.25, green: 0.85, blue: 0.48, alpha: 1)
    static let endUIColor = UIColor(red: 0.95, green: 0.32, blue: 0.38, alpha: 1)
    static let canvasBG = Color(uiColor: canvasBGUIColor); static let passage = Color(uiColor: passageUIColor)
    static let wall = Color(uiColor: wallUIColor); static let visited = Color(uiColor: visitedUIColor)
    static let path = Color(uiColor: pathUIColor); static let start = Color(uiColor: startUIColor)
    static let end = Color(uiColor: endUIColor)
}
// MARK: - 网格工具
private func mazeIdx(_ c: MazeLabCoord, _ n: Int) -> Int { c.row * n + c.col }
private func mazeDirections() -> [(Int, Int)] { [(0, -1), (1, 0), (0, 1), (-1, 0)] }
// 返回 a 侧墙键与 b 侧墙键；不相邻返回 nil。
private func mazeWallKeys(a: MazeLabCoord, b: MazeLabCoord) -> (WritableKeyPath<MazeLabCell, Bool>, WritableKeyPath<MazeLabCell, Bool>)? {
    if b.row == a.row - 1, b.col == a.col { return (\MazeLabCell.top, \MazeLabCell.bottom) }
    if b.row == a.row + 1, b.col == a.col { return (\MazeLabCell.bottom, \MazeLabCell.top) }
    if b.col == a.col - 1, b.row == a.row { return (\MazeLabCell.left, \MazeLabCell.right) }
    if b.col == a.col + 1, b.row == a.row { return (\MazeLabCell.right, \MazeLabCell.left) }
    return nil
}
func mazeLabApplyStep(_ cells: inout [MazeLabCell], n: Int, step: MazeLabStep) {
    guard let (ka, kb) = mazeWallKeys(a: step.a, b: step.b) else { return }
    let ia = mazeIdx(step.a, n), ib = mazeIdx(step.b, n)
    guard cells.indices.contains(ia), cells.indices.contains(ib) else { return }
    cells[ia][keyPath: ka] = !step.carve; cells[ib][keyPath: kb] = !step.carve
}
private func mazeIsOpen(_ cells: [MazeLabCell], n: Int, a: MazeLabCoord, b: MazeLabCoord) -> Bool {
    guard let (ka, _) = mazeWallKeys(a: a, b: b) else { return false }
    let ia = mazeIdx(a, n)
    return cells.indices.contains(ia) && !cells[ia][keyPath: ka]
}
// MARK: - 四种生成算法（返回步骤序列）
enum MazeLabAlgorithms {
    static func blankCells(n: Int, open: Bool) -> [MazeLabCell] {
        let w = !open
        return Array(repeating: MazeLabCell(top: w, right: w, bottom: w, left: w), count: n * n)
    }
    static func steps(for a: MazeLabAlgorithm, n: Int) -> [MazeLabStep] {
        switch a { case .dfs: return dfs(n: n); case .kruskal: return kruskal(n: n); case .prim: return prim(n: n); default: return division(n: n) }
    }
    static func dfs(n: Int) -> [MazeLabStep] {
        guard n > 0 else { return [] }
        var seen = Array(repeating: false, count: n * n), steps: [MazeLabStep] = []
        let seed = MazeLabCoord(row: Int.random(in: 0..<n), col: Int.random(in: 0..<n))
        var stack = [seed]
        seen[mazeIdx(seed, n)] = true
        while let cur = stack.last {
            var next: [MazeLabCoord] = []
            for d in mazeDirections() {
                let r = cur.row + d.0, c = cur.col + d.1
                guard r >= 0, r < n, c >= 0, c < n else { continue }
                let p = MazeLabCoord(row: r, col: c)
                if !seen[mazeIdx(p, n)] { next.append(p) }
            }
            if let p = next.randomElement() {
                seen[mazeIdx(p, n)] = true
                steps.append(MazeLabStep(a: cur, b: p, carve: true))
                stack.append(p)
            } else { stack.removeLast() }
        }
        return steps
    }
    static func kruskal(n: Int) -> [MazeLabStep] {
        guard n > 0 else { return [] }
        var parent = Array(0..<(n * n))
        func find(_ x: Int) -> Int {
            var r = x
            while parent[r] != r { r = parent[r] }
            var i = x
            while parent[i] != i { let t = parent[i]; parent[i] = r; i = t }
            return r
        }
        var edges: [MazeLabStep] = []
        for r in 0..<n {
            for c in 0..<n {
                if r + 1 < n { edges.append(MazeLabStep(a: MazeLabCoord(row: r, col: c), b: MazeLabCoord(row: r + 1, col: c), carve: true)) }
                if c + 1 < n { edges.append(MazeLabStep(a: MazeLabCoord(row: r, col: c), b: MazeLabCoord(row: r, col: c + 1), carve: true)) }
            }
        }
        edges.shuffle()
        var steps: [MazeLabStep] = []
        for e in edges {
            let ra = find(mazeIdx(e.a, n)), rb = find(mazeIdx(e.b, n))
            if ra != rb { parent[ra] = rb; steps.append(e) }
        }
        return steps
    }
    static func prim(n: Int) -> [MazeLabStep] {
        guard n > 0 else { return [] }
        var inside = Array(repeating: false, count: n * n), border: [MazeLabStep] = []
        func expand(_ from: MazeLabCoord) {
            for d in mazeDirections() {
                let r = from.row + d.0, c = from.col + d.1
                guard r >= 0, r < n, c >= 0, c < n else { continue }
                let p = MazeLabCoord(row: r, col: c)
                if !inside[mazeIdx(p, n)] { border.append(MazeLabStep(a: from, b: p, carve: true)) }
            }
        }
        let seed = MazeLabCoord(row: Int.random(in: 0..<n), col: Int.random(in: 0..<n))
        inside[mazeIdx(seed, n)] = true; expand(seed)
        var steps: [MazeLabStep] = []
        while !border.isEmpty {
            let e = border.remove(at: Int.random(in: 0..<border.count))
            let p = e.b, idx = mazeIdx(p, n)
            if inside[idx] { continue }
            inside[idx] = true; steps.append(e); expand(p)
        }
        return steps
    }
    static func division(n: Int) -> [MazeLabStep] {
        guard n > 0 else { return [] }
        var steps: [MazeLabStep] = []
        func split(r0: Int, r1: Int, c0: Int, c1: Int) {
            let h = r1 - r0 + 1, w = c1 - c0 + 1
            guard h > 1 || w > 1 else { return }
            let horizontal = h > w ? true : (w > h ? false : Bool.random())
            if horizontal, h > 1 {
                let wr = Int.random(in: r0..<r1), gap = Int.random(in: c0...c1)
                for c in c0...c1 where c != gap {
                    steps.append(MazeLabStep(a: MazeLabCoord(row: wr, col: c), b: MazeLabCoord(row: wr + 1, col: c), carve: false))
                }
                split(r0: r0, r1: wr, c0: c0, c1: c1); split(r0: wr + 1, r1: r1, c0: c0, c1: c1)
            } else if w > 1 {
                let wc = Int.random(in: c0..<c1), gap = Int.random(in: r0...r1)
                for r in r0...r1 where r != gap {
                    steps.append(MazeLabStep(a: MazeLabCoord(row: r, col: wc), b: MazeLabCoord(row: r, col: wc + 1), carve: false))
                }
                split(r0: r0, r1: r1, c0: c0, c1: wc); split(r0: r0, r1: r1, c0: wc + 1, c1: c1)
            }
        }
        split(r0: 0, r1: n - 1, c0: 0, c1: n - 1)
        return steps
    }
}
// MARK: - BFS / A* 寻路
enum MazeLabPathfinding {
    private static func trace(parent: [Int], s: Int, e: Int, n: Int, ok: Bool) -> [MazeLabCoord] {
        guard ok else { return [] }
        var out: [MazeLabCoord] = [], cur = e
        while cur != -1 {
            out.append(MazeLabCoord(row: cur / n, col: cur % n))
            if cur == s { break }
            cur = parent[cur]
        }
        return Array(out.reversed())
    }
    static func bfs(cells: [MazeLabCell], n: Int, start: MazeLabCoord, end: MazeLabCoord) -> MazeLabPathResult {
        let s = mazeIdx(start, n), e = mazeIdx(end, n)
        guard cells.indices.contains(s), cells.indices.contains(e) else { return MazeLabPathResult(visitedOrder: [], path: [], success: false) }
        var seen = Array(repeating: false, count: n * n), parent = Array(repeating: -1, count: n * n)
        var order: [MazeLabCoord] = [], queue = [s], head = 0
        seen[s] = true
        while head < queue.count {
            let cur = queue[head]; head += 1
            order.append(MazeLabCoord(row: cur / n, col: cur % n))
            if cur == e { break }
            let cc = MazeLabCoord(row: cur / n, col: cur % n)
            for d in mazeDirections() {
                let r = cc.row + d.0, c = cc.col + d.1
                guard r >= 0, r < n, c >= 0, c < n else { continue }
                let p = MazeLabCoord(row: r, col: c), idx = mazeIdx(p, n)
                guard !seen[idx], mazeIsOpen(cells, n: n, a: cc, b: p) else { continue }
                seen[idx] = true; parent[idx] = cur; queue.append(idx)
            }
        }
        return MazeLabPathResult(visitedOrder: order, path: trace(parent: parent, s: s, e: e, n: n, ok: seen[e]), success: seen[e])
    }
    static func astar(cells: [MazeLabCell], n: Int, start: MazeLabCoord, end: MazeLabCoord) -> MazeLabPathResult {
        let s = mazeIdx(start, n), e = mazeIdx(end, n)
        guard cells.indices.contains(s), cells.indices.contains(e) else { return MazeLabPathResult(visitedOrder: [], path: [], success: false) }
        func h(_ i: Int) -> Int { abs(i / n - end.row) + abs(i % n - end.col) }
        var g = Array(repeating: Int.max, count: n * n), from = Array(repeating: -1, count: n * n)
        var closed = Array(repeating: false, count: n * n), open = [s], order: [MazeLabCoord] = []
        g[s] = 0
        while !open.isEmpty {
            var best = 0
            for i in 1..<open.count where g[open[i]] + h(open[i]) < g[open[best]] + h(open[best]) { best = i }
            let cur = open.remove(at: best)
            if closed[cur] { continue }
            closed[cur] = true; order.append(MazeLabCoord(row: cur / n, col: cur % n))
            if cur == e { break }
            let cc = MazeLabCoord(row: cur / n, col: cur % n)
            for d in mazeDirections() {
                let r = cc.row + d.0, c = cc.col + d.1
                guard r >= 0, r < n, c >= 0, c < n else { continue }
                let p = MazeLabCoord(row: r, col: c), idx = mazeIdx(p, n)
                guard !closed[idx], mazeIsOpen(cells, n: n, a: cc, b: p) else { continue }
                let tentative = g[cur] + 1
                if tentative < g[idx] { from[idx] = cur; g[idx] = tentative; if !open.contains(idx) { open.append(idx) } }
            }
        }
        return MazeLabPathResult(visitedOrder: order, path: trace(parent: from, s: s, e: e, n: n, ok: closed[e]), success: closed[e])
    }
}
// MARK: - 状态仓库
@MainActor
final class MazeLabStore: ObservableObject {
    @Published var phase: MazeLabPhase = .idle
    @Published var algorithm: MazeLabAlgorithm = .dfs
    @Published var pathAlgorithm: MazeLabPathAlgorithm = .bfs
    @Published var pickMode: MazeLabPickMode = .start
    @Published var gridSize: Int = 10
    @Published var cells: [MazeLabCell] = []
    @Published var steps: [MazeLabStep] = []
    @Published var appliedStepCount: Int = 0
    @Published var start = MazeLabCoord(row: 0, col: 0)
    @Published var end = MazeLabCoord(row: 9, col: 9)
    @Published var speed: Double = 40
    @Published var isPlaying = false
    @Published var pathResult: MazeLabPathResult?
    @Published var revealedVisitCount = 0
    @Published var revealedPathCount = 0
    @Published var generationSeconds: Double = 0
    @Published var comparison: [MazeLabComparisonRow] = []
    @Published var statusMessage: String?
    private var fraction: Double = 0
    private var tick: AnyCancellable?
    init() {
        reset()
        tick = Timer.publish(every: 0.02, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.onTick() }
    }
    var wallCount: Int {
        var total = 0
        for r in 0..<gridSize {
            for c in 0..<gridSize {
                let m = cells[r * gridSize + c]
                if m.top { total += 1 }; if m.left { total += 1 }
                if r == gridSize - 1 && m.bottom { total += 1 }
                if c == gridSize - 1 && m.right { total += 1 }
            }
        }
        return total
    }
    var pathLength: Int { pathResult?.path.count ?? 0 }; var visitedCount: Int { pathResult?.visitedOrder.count ?? 0 }
    func setGridSize(_ value: Int) { gridSize = value; reset() }
    func reset() {
        isPlaying = false; phase = .idle; steps = []; appliedStepCount = 0; fraction = 0; generationSeconds = 0
        cells = MazeLabAlgorithms.blankCells(n: gridSize, open: false)
        start = MazeLabCoord(row: 0, col: 0); end = MazeLabCoord(row: gridSize - 1, col: gridSize - 1)
        pathResult = nil; revealedVisitCount = 0; revealedPathCount = 0; statusMessage = nil
    }
    func generate() {
        let t0 = Date()
        let generated = MazeLabAlgorithms.steps(for: algorithm, n: gridSize)
        generationSeconds = Date().timeIntervalSince(t0)
        steps = generated; appliedStepCount = 0; fraction = 0
        cells = MazeLabAlgorithms.blankCells(n: gridSize, open: algorithm.startsOpen)
        pathResult = nil; revealedVisitCount = 0; revealedPathCount = 0
        phase = .generating; isPlaying = true; statusMessage = "生成中：\(algorithm.displayName)"
    }
    func togglePlay() {
        guard phase == .generating || phase == .searching || phase == .done else { return }
        isPlaying.toggle()
    }
    func stepOnce() {
        switch phase {
        case .generating:
            guard appliedStepCount < steps.count else { return }
            var updated = cells
            mazeLabApplyStep(&updated, n: gridSize, step: steps[appliedStepCount])
            cells = updated; appliedStepCount += 1
            if appliedStepCount >= steps.count { finish() }
        case .searching, .done:
            guard let r = pathResult else { return }
            if revealedVisitCount < r.visitedOrder.count { revealedVisitCount += 1 }
            else if revealedPathCount < r.path.count { revealedPathCount += 1 }
            if revealedVisitCount >= r.visitedOrder.count && revealedPathCount >= r.path.count { isPlaying = false; phase = .done }
        default: break
        }
    }
    func tapCell(row: Int, col: Int) {
        let c = MazeLabCoord(row: row, col: col)
        if pickMode == .start { guard c != end else { return }; start = c }
        else { guard c != start else { return }; end = c }
        pathResult = nil; revealedVisitCount = 0; revealedPathCount = 0
        if phase == .done || phase == .searching { phase = .ready }
        isPlaying = false
    }
    func runPathfinding() {
        guard phase == .ready else { statusMessage = "请先完成迷宫生成"; return }
        let r: MazeLabPathResult
        switch pathAlgorithm {
        case .bfs: r = MazeLabPathfinding.bfs(cells: cells, n: gridSize, start: start, end: end)
        case .astar: r = MazeLabPathfinding.astar(cells: cells, n: gridSize, start: start, end: end)
        }
        pathResult = r; revealedVisitCount = 0; revealedPathCount = 0; fraction = 0
        phase = .searching; isPlaying = true
        statusMessage = r.success ? "找到路径，访问 \(r.visitedOrder.count) 个节点" : "起点与终点不连通"
    }
    func runComparison() {
        var rows: [MazeLabComparisonRow] = []
        for algo in MazeLabAlgorithm.allCases {
            let t0 = Date()
            let s = MazeLabAlgorithms.steps(for: algo, n: gridSize)
            rows.append(MazeLabComparisonRow(id: algo.rawValue, algorithm: algo, stepCount: s.count, seconds: Date().timeIntervalSince(t0)))
        }
        comparison = rows
        statusMessage = "已在 \(gridSize)×\(gridSize) 下完成四种算法对比"
    }
    private func onTick() {
        guard isPlaying else { return }
        if phase == .generating { advanceGeneration() }
        else if phase == .searching || phase == .done { advanceSearch() }
    }
    private func advanceGeneration() {
        fraction += speed * 0.02
        let n = Int(fraction)
        guard n > 0 else { return }
        fraction -= Double(n)
        var updated = cells
        for _ in 0..<n where appliedStepCount < steps.count {
            mazeLabApplyStep(&updated, n: gridSize, step: steps[appliedStepCount])
            appliedStepCount += 1
        }
        cells = updated
        if appliedStepCount >= steps.count { finish() }
    }
    private func finish() {
        isPlaying = false; fraction = 0; phase = .ready
        statusMessage = "生成完成，共 \(steps.count) 步"
    }
    private func advanceSearch() {
        guard let r = pathResult else { return }
        fraction += speed * 0.02
        let n = Int(fraction)
        guard n > 0 else { return }
        fraction -= Double(n)
        if revealedVisitCount < r.visitedOrder.count { revealedVisitCount = min(r.visitedOrder.count, revealedVisitCount + n) }
        else if revealedPathCount < r.path.count { revealedPathCount = min(r.path.count, revealedPathCount + n) }
        if revealedVisitCount >= r.visitedOrder.count && revealedPathCount >= r.path.count { isPlaying = false; phase = .done }
    }
}
