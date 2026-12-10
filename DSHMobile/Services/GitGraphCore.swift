import Foundation
import SwiftUI

// MARK: - 提交节点配色（Codable 便于将来持久化，String rawValue 安全）
enum CommitColor: String, Codable, CaseIterable {
    case blue, green, orange, purple, red, teal, gray

    var swiftUIColor: Color {
        switch self {
        case .blue:   return .blue
        case .green:  return .green
        case .orange: return .orange
        case .purple: return .purple
        case .red:    return .red
        case .teal:   return .teal
        case .gray:   return .gray
        }
    }
}

// MARK: - 一个提交（DAG 节点）
struct GitCommit: Identifiable, Codable {
    let id: String
    let message: String
    let author: String
    let time: String
    let parents: [String]
    let branch: String
    let color: CommitColor
}

// MARK: - 一个教学场景 = 一张提交 DAG
struct CommitScenario: Identifiable, Codable {
    let id: String
    let title: String
    let summary: String
    let explanation: String
    let headID: String
    let commits: [GitCommit]
}

// MARK: - 布局后的渲染节点（含坐标）
struct GraphNode: Identifiable {
    let id: String
    let commit: GitCommit
    let x: CGFloat
    let y: CGFloat
    let depth: Int
    let lane: Int
    var onHeadPath: Bool = false
    var isHead: Bool = false
}

// MARK: - 分支图例条目（用 Identifiable，避免对元组取 keypath）
struct BranchLegend: Identifiable {
    let id: String
    let branch: String
    let lane: Int
    let color: CommitColor
}

// MARK: - 命令速查条目
struct GitCommand: Identifiable {
    let id: UUID
    let command: String
    let detail: String

    init(command: String, detail: String) {
        self.id = UUID()
        self.command = command
        self.detail = detail
    }
}

// MARK: - 核心：场景数据 + 拓扑布局 + 进度持久化
final class GitGraphCore {
    static let shared = GitGraphCore()
    private init() {}

    // 布局参数
    let padding: CGFloat = 46
    let laneWidth: CGFloat = 104
    let rowHeight: CGFloat = 74

    /// 内置场景（线性 / feature 合并 / rebase / 冲突修复）
    lazy var scenarios: [CommitScenario] = GitGraphCore.buildScenarios()

    /// Git 命令速查表
    let commands: [GitCommand] = [
        GitCommand(command: "git init", detail: "在当前目录初始化一个新的 Git 仓库。"),
        GitCommand(command: "git clone <url>", detail: "把远程仓库完整复制到本地。"),
        GitCommand(command: "git status", detail: "查看工作区与暂存区的改动状态。"),
        GitCommand(command: "git add <file>", detail: "把文件改动加入暂存区，准备提交。"),
        GitCommand(command: "git commit -m \"说明\"", detail: "把暂存区内容提交成一个新节点。"),
        GitCommand(command: "git branch <name>", detail: "创建一个新的分支指针。"),
        GitCommand(command: "git checkout -b <name>", detail: "新建并立刻切换到该分支。"),
        GitCommand(command: "git merge <branch>", detail: "把指定分支合并进当前分支，通常生成合并提交。"),
        GitCommand(command: "git rebase <branch>", detail: "把当前分支提交重放到目标分支顶端，历史更线性。"),
        GitCommand(command: "git cherry-pick <id>", detail: "把某个提交单独复制到当前分支。"),
        GitCommand(command: "git reset --hard <id>", detail: "把 HEAD 与工作区回退到指定提交，谨慎使用。"),
        GitCommand(command: "git log --graph", detail: "以图形方式查看提交历史，便于观察分叉与合并。")
    ]

    // MARK: 拓扑布局：按深度分层 + 按分支分配泳道，计算 x/y
    func layout(scenario: CommitScenario) -> [GraphNode] {
        let commits = scenario.commits
        var byID: [String: GitCommit] = [:]
        for c in commits { byID[c.id] = c }

        // 1) 深度 = 到根节点的最长路径（父提交先于子提交）
        var depths: [String: Int] = [:]
        var visiting: Set<String> = []
        func depth(of id: String) -> Int {
            if let d = depths[id] { return d }
            guard let c = byID[id] else { return 0 }
            if visiting.contains(id) { return 0 } // 防御意外环
            visiting.insert(id)
            let d = c.parents.map { depth(of: $0) }.max().map { $0 + 1 } ?? 0
            visiting.remove(id)
            depths[id] = d
            return d
        }
        for c in commits { _ = depth(of: c.id) }

        // 2) 分支 -> 泳道（main 固定在第 0 道）
        let lanes = branchLanes(for: scenario)
        let path = headPath(scenario: scenario)

        // 3) 生成节点坐标
        var nodes: [GraphNode] = []
        for c in commits {
            let d = depths[c.id] ?? 0
            let lane = lanes[c.branch] ?? 0
            nodes.append(GraphNode(
                id: c.id,
                commit: c,
                x: padding + CGFloat(lane) * laneWidth,
                y: padding + CGFloat(d) * rowHeight,
                depth: d,
                lane: lane,
                onHeadPath: path.contains(c.id),
                isHead: c.id == scenario.headID
            ))
        }
        return nodes
    }

    /// 从 HEAD 沿第一父提交回溯到 root，得到高亮路径
    func headPath(scenario: CommitScenario) -> Set<String> {
        var byID: [String: GitCommit] = [:]
        for c in scenario.commits { byID[c.id] = c }

        var result = Set<String>()
        var current: String? = scenario.headID
        var guardCount = 0
        while let id = current, let c = byID[id], guardCount < 200 {
            result.insert(id)
            current = c.parents.first
            guardCount += 1
        }
        return result
    }

    /// 分支图例：分支名、泳道、代表色
    func branchLegend(for scenario: CommitScenario) -> [BranchLegend] {
        let lanes = branchLanes(for: scenario)
        var branchColor: [String: CommitColor] = [:]
        for c in scenario.commits { branchColor[c.branch] = c.color }

        let items = lanes.map {
            BranchLegend(
                id: $0.key,
                branch: $0.key,
                lane: $0.value,
                color: branchColor[$0.key] ?? .gray
            )
        }
        return items.sorted { $0.lane < $1.lane }
    }

    private func branchLanes(for scenario: CommitScenario) -> [String: Int] {
        var ordered: [String] = []
        for c in scenario.commits where !ordered.contains(c.branch) { ordered.append(c.branch) }
        if let idx = ordered.firstIndex(of: "main"), idx != 0 {
            ordered.remove(at: idx)
            ordered.insert("main", at: 0)
        }
        var result: [String: Int] = [:]
        for (i, branch) in ordered.enumerated() { result[branch] = i }
        return result
    }

    // MARK: - 学习进度（UserDefaults + Codable）
    private let progressKey = "GitGraphLab.viewedScenarios"

    func loadViewed() -> Set<String> {
        guard let data = UserDefaults.standard.data(forKey: progressKey),
              let arr = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return Set(arr)
    }

    func saveViewed(_ set: Set<String>) {
        let arr = set.sorted()
        if let data = try? JSONEncoder().encode(arr) {
            UserDefaults.standard.set(data, forKey: progressKey)
        }
    }

    // MARK: - 场景数据
    private static func buildScenarios() -> [CommitScenario] {
        let s1 = CommitScenario(
            id: "linear",
            title: "线性历史",
            summary: "一条直线，每个提交只有一个父节点",
            explanation: "最基础的提交历史：提交按时间顺序首尾相连，没有分叉。HEAD 指向最新的提交，沿父指针可一路回到根节点。",
            headID: "c4",
            commits: [
                GitCommit(id: "c1", message: "初始化项目", author: "李四", time: "周一 09:00", parents: [], branch: "main", color: .blue),
                GitCommit(id: "c2", message: "搭建基础页面", author: "王五", time: "周一 14:20", parents: ["c1"], branch: "main", color: .blue),
                GitCommit(id: "c3", message: "修复首页闪退", author: "赵六", time: "周二 10:05", parents: ["c2"], branch: "main", color: .blue),
                GitCommit(id: "c4", message: "发布 v1.0", author: "李四", time: "周三 16:30", parents: ["c3"], branch: "main", color: .blue)
            ]
        )

        let s2 = CommitScenario(
            id: "merge",
            title: "feature 分支合并",
            summary: "分叉后通过 merge 合并，产生合并提交",
            explanation: "从 c2 分出 feature 分支完成收藏功能，再合回 main。合并提交 m1 有两个父节点（c2 与 f2），这是分叉重新汇合的位置。",
            headID: "c5",
            commits: [
                GitCommit(id: "c1", message: "初始化项目", author: "李四", time: "周一 09:00", parents: [], branch: "main", color: .blue),
                GitCommit(id: "c2", message: "搭建网络层", author: "王五", time: "周一 15:30", parents: ["c1"], branch: "main", color: .blue),
                GitCommit(id: "f1", message: "新增收藏功能", author: "赵六", time: "周二 11:00", parents: ["c2"], branch: "feature", color: .green),
                GitCommit(id: "f2", message: "收藏列表交互", author: "赵六", time: "周二 17:40", parents: ["f1"], branch: "feature", color: .green),
                GitCommit(id: "m1", message: "合并 feature 分支", author: "李四", time: "周三 10:15", parents: ["c2", "f2"], branch: "main", color: .purple),
                GitCommit(id: "c5", message: "发布 v1.1", author: "李四", time: "周三 18:00", parents: ["m1"], branch: "main", color: .blue)
            ]
        )

        let s3 = CommitScenario(
            id: "rebase",
            title: "rebase 变基",
            summary: "把 feature 提交重放到 main 顶端，历史更线性",
            explanation: "feature 的提交被逐个重放到最新的 main 之后，形成一条更线性的历史。注意：rebase 会生成新的提交 id，已推送的提交不要随意变基。",
            headID: "f2",
            commits: [
                GitCommit(id: "c1", message: "初始化项目", author: "李四", time: "周一 09:00", parents: [], branch: "main", color: .blue),
                GitCommit(id: "c2", message: "优化首页性能", author: "王五", time: "周一 16:00", parents: ["c1"], branch: "main", color: .blue),
                GitCommit(id: "f1", message: "重放：新增暗黑模式", author: "赵六", time: "周二 13:20", parents: ["c2"], branch: "feature", color: .orange),
                GitCommit(id: "f2", message: "重放：暗黑模式细节", author: "赵六", time: "周二 15:10", parents: ["f1"], branch: "feature", color: .orange)
            ]
        )

        let s4 = CommitScenario(
            id: "conflict",
            title: "冲突修复",
            summary: "两条分支改动同一处，手动解决后再提交",
            explanation: "main 与 feature 同时修改了配置解析逻辑，合并时产生冲突。解决冲突后提交 m1，它同时连接两条分支的改动。",
            headID: "c4",
            commits: [
                GitCommit(id: "c1", message: "初始化配置模块", author: "李四", time: "周一 09:30", parents: [], branch: "main", color: .blue),
                GitCommit(id: "c2", message: "修改配置解析逻辑", author: "王五", time: "周一 14:00", parents: ["c1"], branch: "main", color: .blue),
                GitCommit(id: "f1", message: "同时修改配置解析", author: "赵六", time: "周一 15:20", parents: ["c1"], branch: "feature", color: .red),
                GitCommit(id: "m1", message: "解决冲突并合并", author: "李四", time: "周二 11:45", parents: ["c2", "f1"], branch: "main", color: .teal),
                GitCommit(id: "c4", message: "回归测试通过", author: "王五", time: "周二 17:00", parents: ["m1"], branch: "main", color: .blue)
            ]
        )

        return [s1, s2, s3, s4]
    }
}
