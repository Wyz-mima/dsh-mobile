import Foundation
import SwiftUI

// MARK: - 命令目录与模糊匹配
// 与 CommandPaletteView.swift 配套；主代理 switch command.id 时请直接使用下列常量。

/// 稳定命令 ID。字符串一经发布不再改动，避免接线漂移。
enum CmdPaletteID {
    // 功能入口（15 个代表性现有模块）
    static let quickPhrases = "feature.quick_phrases"
    static let personaLibrary = "feature.persona_library"
    static let privacyCenter = "feature.privacy_center"
    static let knowledgeGraph = "feature.knowledge_graph"
    static let codeWorkspace = "feature.code_workspace"
    static let mcpServers = "feature.mcp_servers"
    static let toolPipeline = "feature.tool_pipeline"
    static let snippetLibrary = "feature.snippet_library"
    static let sessionInsights = "feature.session_insights"
    static let localModels = "feature.local_models"
    static let plugins = "feature.plugins"
    static let sandbox = "feature.sandbox"
    static let developerToolbox = "feature.developer_toolbox"
    static let audioScope = "feature.audio_scope"
    static let liveActivity = "feature.live_activity"

    // 快捷操作
    static let clearInput = "action.clear_input"
    static let switchPersona = "action.switch_persona"
    static let incognito = "action.incognito"

    // 快捷键提示（也会回调，主代理可忽略）
    static let shortcutOpen = "shortcut.open_palette"
    static let shortcutNewSession = "shortcut.new_session"
    static let shortcutSend = "shortcut.send"
    static let shortcutSearch = "shortcut.search"

    /// 会话命令：id = "session." + 业务会话 id
    static func session(_ id: String) -> String { "session.\(id)" }
}

enum CmdPaletteCatalog {
    static let features: [PaletteCommand] = [
        PaletteCommand(id: CmdPaletteID.quickPhrases, title: "快捷短语", subtitle: "管理常用短语，一键插入输入框",
                       symbol: "text.bubble", group: .feature, keywords: ["快捷短语", "短语", "kuaijie", "phrase"]),
        PaletteCommand(id: CmdPaletteID.personaLibrary, title: "角色库", subtitle: "浏览并管理预设角色",
                       symbol: "person.2", group: .feature, keywords: ["角色", "角色库", "persona", "juese"]),
        PaletteCommand(id: CmdPaletteID.privacyCenter, title: "隐私中心", subtitle: "数据治理与隐私设置",
                       symbol: "hand.raised", group: .feature, keywords: ["隐私", "数据治理", "隐私中心", "privacy"]),
        PaletteCommand(id: CmdPaletteID.knowledgeGraph, title: "知识图谱", subtitle: "查看知识节点与关联",
                       symbol: "network", group: .feature, keywords: ["知识图谱", "图谱", "graph", "zhishi"]),
        PaletteCommand(id: CmdPaletteID.codeWorkspace, title: "代码工作区", subtitle: "文件、审查与统计",
                       symbol: "code", group: .feature, keywords: ["代码工作区", "代码", "workspace", "daima"]),
        PaletteCommand(id: CmdPaletteID.mcpServers, title: "MCP 服务", subtitle: "管理 MCP 服务器连接",
                       symbol: "server.rack", group: .feature, keywords: ["mcp", "服务器", "mcp服务", "server"]),
        PaletteCommand(id: CmdPaletteID.toolPipeline, title: "工具流水线", subtitle: "编排与运行自动化流水线",
                       symbol: "arrow.triangle.branch", group: .feature, keywords: ["工具流水线", "流水线", "pipeline", "liushuixian"]),
        PaletteCommand(id: CmdPaletteID.snippetLibrary, title: "代码片段库", subtitle: "收藏与检索常用代码",
                       symbol: "bookmark", group: .feature, keywords: ["代码片段", "片段", "snippet", "daima"]),
        PaletteCommand(id: CmdPaletteID.sessionInsights, title: "会话洞察", subtitle: "统计与趋势分析",
                       symbol: "chart.line.uptrend.xyaxis", group: .feature, keywords: ["会话洞察", "洞察", "统计", "insights"]),
        PaletteCommand(id: CmdPaletteID.localModels, title: "本地模型", subtitle: "下载与切换本地推理模型",
                       symbol: "cpu", group: .feature, keywords: ["本地模型", "模型", "local model", "moxing"]),
        PaletteCommand(id: CmdPaletteID.plugins, title: "插件中心", subtitle: "启用与管理插件",
                       symbol: "puzzlepiece", group: .feature, keywords: ["插件", "插件中心", "plugin", "chajian"]),
        PaletteCommand(id: CmdPaletteID.sandbox, title: "沙箱环境", subtitle: "隔离运行脚本与代码",
                       symbol: "lock.shield", group: .feature, keywords: ["沙箱", "运行环境", "sandbox", "shaxiang"]),
        PaletteCommand(id: CmdPaletteID.developerToolbox, title: "开发者工具箱", subtitle: "格式化、编码与调试工具",
                       symbol: "wrench", group: .feature, keywords: ["开发者工具箱", "工具箱", "toolbox", "kaifa"]),
        PaletteCommand(id: CmdPaletteID.audioScope, title: "音频分析", subtitle: "录音、转写与音频示波",
                       symbol: "waveform", group: .feature, keywords: ["音频", "音频分析", "audio", "yinpin"]),
        PaletteCommand(id: CmdPaletteID.liveActivity, title: "实时活动", subtitle: "锁屏与灵动岛实时状态",
                       symbol: "dot.radiowaves.left.and.right", group: .feature, keywords: ["实时活动", "live activity", "shishi"])
    ]

    static let actions: [PaletteCommand] = [
        PaletteCommand(id: CmdPaletteID.clearInput, title: "清空输入", subtitle: "清空当前输入框内容",
                       symbol: "trash", group: .action, keywords: ["清空", "清空输入", "清除", "qingkong", "clear"], shortcut: ""),
        PaletteCommand(id: CmdPaletteID.switchPersona, title: "切换角色", subtitle: "打开角色库并切换当前角色",
                       symbol: "person.crop.circle", group: .action, keywords: ["切换角色", "角色", "qiehuan", "persona"], shortcut: ""),
        PaletteCommand(id: CmdPaletteID.incognito, title: "无痕模式", subtitle: "开启或关闭无痕会话",
                       symbol: "eye.slash", group: .action, keywords: ["无痕", "无痕模式", "隐私", "incognito", "wuhen"], shortcut: "")
    ]

    static let shortcuts: [PaletteCommand] = [
        PaletteCommand(id: CmdPaletteID.shortcutOpen, title: "打开命令面板", subtitle: "在任意界面唤起全局搜索",
                       symbol: "command", group: .shortcut, keywords: ["快捷键", "命令面板", "command k"], shortcut: "⌘K"),
        PaletteCommand(id: CmdPaletteID.shortcutNewSession, title: "新建会话", subtitle: "开始一轮全新对话",
                       symbol: "square.and.pencil", group: .shortcut, keywords: ["快捷键", "新建会话", "new session"], shortcut: "⌘N"),
        PaletteCommand(id: CmdPaletteID.shortcutSend, title: "发送消息", subtitle: "提交当前输入内容",
                       symbol: "paperplane", group: .shortcut, keywords: ["快捷键", "发送消息", "send"], shortcut: "⌘↵"),
        PaletteCommand(id: CmdPaletteID.shortcutSearch, title: "全局搜索", subtitle: "搜索历史会话与知识库",
                       symbol: "magnifyingglass", group: .shortcut, keywords: ["快捷键", "全局搜索", "search"], shortcut: "⌘F")
    ]

    static var commands: [PaletteCommand] { features + actions + shortcuts }

    static func sessionCommand(_ session: CmdPaletteSession) -> PaletteCommand {
        let detail = session.updatedAt.isEmpty ? "会话快速跳转" : "会话 · \(session.updatedAt)"
        return PaletteCommand(id: CmdPaletteID.session(session.id),
                              title: session.title,
                              subtitle: detail,
                              symbol: "bubble.left.and.bubble.right",
                              group: .session,
                              keywords: ["会话", "历史", "跳转", "session", session.title],
                              shortcut: "")
    }
}

enum CmdPaletteMatcher {
    /// 即时模糊过滤：按得分降序，同分按 id 稳定排序。
    static func rank(_ commands: [PaletteCommand], query: String) -> [PaletteCommand] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return commands }
        let scored: [(command: PaletteCommand, score: Int)] = commands.compactMap { command in
            guard let value = score(command, query: q) else { return nil }
            return (command, value)
        }
        return scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.command.id < rhs.command.id
        }.map { $0.command }
    }

    static func score(_ command: PaletteCommand, query q: String) -> Int? {
        let title = command.title.lowercased()
        let subtitle = command.subtitle.lowercased()
        let keywords = command.keywords.map { $0.lowercased() }
        if title == q { return 140 }
        if title.hasPrefix(q) { return 120 }
        if title.contains(q) { return 100 }
        if keywords.contains(where: { $0.hasPrefix(q) }) { return 80 }
        if keywords.contains(where: { $0.contains(q) }) { return 60 }
        if subtitle.contains(q) { return 40 }
        if highlightRange(in: command.title, query: q) != nil { return 20 }
        return nil
    }

    /// 子序列匹配，返回首个命中区间供高亮使用；未命中返回 nil。
    static func highlightRange(in text: String, query: String) -> Range<String.Index>? {
        let needle = Array(query.lowercased())
        guard !needle.isEmpty else { return nil }
        var matched = 0
        var start = text.startIndex
        var cursor = text.startIndex
        while cursor < text.endIndex {
            let current = String(text[cursor]).lowercased().first ?? text[cursor]
            if current == needle[matched] {
                if matched == 0 { start = cursor }
                matched += 1
                if matched == needle.count { return start..<text.index(after: cursor) }
            }
            cursor = text.index(after: cursor)
        }
        return nil
    }
}
