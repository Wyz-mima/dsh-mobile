import Foundation
import SwiftUI

// MARK: - 数据模型（全部带 MultimodalStudio 前缀，防止与工程全局符号冲突）

/// 多模态片段类型：文字 / 图片链接 / 音频笔记
enum MultimodalStudioSegmentKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case text, imageLink, audioNote
    var id: String { rawValue }
    /// 名称 / SF Symbol / 系统色集中一处，避免重复 switch
    var meta: (name: String, symbol: String, tint: Color) {
        switch self {
        case .text:      return ("文字", "text.alignleft", .blue)
        case .imageLink: return ("图片链接", "link", .purple)
        case .audioNote: return ("音频片段", "waveform", .orange)
        }
    }
    var displayName: String { meta.name }
    var symbol: String { meta.symbol }
    var tint: Color { meta.tint }
    var placeholder: String {
        switch self {
        case .text:      return "输入文字描述…"
        case .imageLink: return "输入图片链接 URL…"
        case .audioNote: return "输入音频片段的文字说明…"
        }
    }
}

/// 工作台中的单个内容片段
struct MultimodalStudioSegment: Identifiable, Codable, Hashable {
    var id: UUID; var kind: MultimodalStudioSegmentKind; var content: String
}

/// AI / 本地生成的综合分析结果；origin = "ai" / "local"
struct MultimodalStudioAnalysis: Codable, Hashable {
    var title: String; var summary: String; var tags: [String]; var seoKeywords: [String]; var origin: String
}

/// 已保存的多模态方案
struct MultimodalStudioBrief: Identifiable, Codable, Hashable {
    var id: UUID; var name: String; var segments: [MultimodalStudioSegment]; var analysis: MultimodalStudioAnalysis?; var createdAt: Date
}

/// 草稿的持久化载体
struct MultimodalStudioDraft: Codable { var name: String; var segments: [MultimodalStudioSegment] }

/// 网络层错误（不用 Result<_, String>，String 不符合 Error）
enum MultimodalStudioNetworkError: Error { case offline, invalidResponse, emptyContent }

/// OpenAI chat/completions 兼容响应，只解析所需字段
private struct MultimodalStudioChatResponse: Decodable {
    struct MultimodalStudioChoice: Decodable {
        struct MultimodalStudioMessage: Decodable { let content: String? }
        let message: MultimodalStudioMessage
    }
    let choices: [MultimodalStudioChoice]
}

// MARK: - 核心逻辑

@MainActor
final class MultimodalStudioCore: ObservableObject {
    @Published var briefs: [MultimodalStudioBrief] = []
    @Published var draftName: String = ""
    @Published var draftSegments: [MultimodalStudioSegment] = []
    @Published var draftAnalysis: MultimodalStudioAnalysis?
    @Published var isAnalyzing: Bool = false
    @Published var onlineEnabled: Bool = true
    @Published var selectedBriefID: UUID?
    @Published var lastNotice: String = "已加载演示草稿，可编辑后点击「AI 综合分析」"

    private let defaults: UserDefaults
    private static let briefsKey = "MultimodalStudio.briefs.v1"
    private static let draftKey = "MultimodalStudio.draft.v1"
    private static let onlineKey = "MultimodalStudio.online.v1"
    private let endpoint = "https://api.apisfreellm.com/v1/chat/completions"
    private let apiKey = "free"
    private let modelName = "free-ai"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // 先取局部快照，再赋给 @Published，避免 init 中 self 捕获顺序问题。
        var loadedBriefs: [MultimodalStudioBrief] = []
        if let data = defaults.data(forKey: Self.briefsKey),
           let saved = try? JSONDecoder().decode([MultimodalStudioBrief].self, from: data) { loadedBriefs = saved }
        self.briefs = loadedBriefs.isEmpty ? MultimodalStudioCore.demoBriefs() : loadedBriefs

        var loadedName = ""
        var loadedSegments: [MultimodalStudioSegment] = []
        if let data = defaults.data(forKey: Self.draftKey),
           let saved = try? JSONDecoder().decode(MultimodalStudioDraft.self, from: data) {
            loadedName = saved.name; loadedSegments = saved.segments
        }
        self.draftName = loadedName
        self.draftSegments = loadedSegments.isEmpty ? MultimodalStudioCore.demoSegments() : loadedSegments
        self.draftAnalysis = nil
        self.isAnalyzing = false
        self.onlineEnabled = defaults.object(forKey: Self.onlineKey) as? Bool ?? true
        self.selectedBriefID = nil
    }

    // MARK: - 草稿编辑

    func setDraftName(_ name: String) { draftName = String(name.prefix(60)); persistDraft() }

    func addSegment(kind: MultimodalStudioSegmentKind, content: String) {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draftSegments.append(MultimodalStudioSegment(id: UUID(), kind: kind, content: String(text.prefix(500))))
        persistDraft()
    }

    func updateSegment(id: UUID, content: String) {
        guard let index = draftSegments.firstIndex(where: { $0.id == id }) else { return }
        draftSegments[index].content = String(content.prefix(500)); persistDraft()
    }

    func removeSegment(id: UUID) { draftSegments.removeAll { $0.id == id }; persistDraft() }

    func resetDraftToDemo() {
        draftName = ""; draftSegments = MultimodalStudioCore.demoSegments()
        draftAnalysis = nil; selectedBriefID = nil; persistDraft()
        lastNotice = "已恢复演示草稿"
    }

    func setOnlineEnabled(_ enabled: Bool) {
        onlineEnabled = enabled; defaults.set(enabled, forKey: Self.onlineKey)
        lastNotice = enabled ? "已开启在线 AI 分析" : "已关闭在线 AI，将使用本地降级分析"
    }

    // MARK: - 综合分析

    func analyze() async {
        guard !draftSegments.isEmpty else { lastNotice = "请先添加至少一个内容片段"; return }
        isAnalyzing = true
        defer { isAnalyzing = false }
        let prompt = MultimodalStudioCore.buildPrompt(name: draftName, segments: draftSegments)
        if onlineEnabled {
            do {
                let raw = try await askAI(prompt)
                if var parsed = MultimodalStudioCore.parseAnalysis(from: raw) {
                    parsed.origin = "ai"; draftAnalysis = parsed
                    lastNotice = "AI 综合分析完成（在线）"; return
                }
                lastNotice = "AI 返回格式异常，已启用本地分析（降级）"
            } catch {
                lastNotice = "网络不可用，已启用本地分析（降级）"
            }
        } else {
            lastNotice = "已关闭在线 AI，使用本地分析（降级）"
        }
        var local = MultimodalStudioCore.localAnalysis(name: draftName, segments: draftSegments)
        local.origin = "local"; draftAnalysis = local
    }

    // MARK: - 方案库

    func saveDraftAsBrief(named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !draftSegments.isEmpty else { return }
        let brief = MultimodalStudioBrief(
            id: UUID(), name: String(name.prefix(40)), segments: draftSegments,
            analysis: draftAnalysis, createdAt: Date()
        )
        briefs.insert(brief, at: 0)
        if briefs.count > 30 { briefs = Array(briefs.prefix(30)) }
        selectedBriefID = brief.id; persistBriefs()
        lastNotice = "方案「\(brief.name)」已保存到本地方案库"
    }

    func loadBrief(_ brief: MultimodalStudioBrief) {
        draftName = brief.name; draftSegments = brief.segments; draftAnalysis = brief.analysis
        selectedBriefID = brief.id; persistDraft()
        lastNotice = "已载入方案「\(brief.name)」"
    }

    func deleteBrief(id: UUID) {
        briefs.removeAll { $0.id == id }
        if selectedBriefID == id { selectedBriefID = nil }
        persistBriefs()
    }

    // MARK: - 网络层（async/await，统一风格）

    private func askAI(_ prompt: String) async throws -> String {
        guard let url = URL(string: endpoint) else { throw MultimodalStudioNetworkError.offline }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 12
        let body: [String: Any] = [
            "model": modelName,
            "messages": [["role": "user", "content": prompt]],
            "temperature": 0.3
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(with: request)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else { throw MultimodalStudioNetworkError.invalidResponse }
        let decoded = try JSONDecoder().decode(MultimodalStudioChatResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MultimodalStudioNetworkError.emptyContent
        }
        return content
    }

    // MARK: - Prompt 与解析

    private static func buildPrompt(name: String, segments: [MultimodalStudioSegment]) -> String {
        var lines = ["你是多模态内容理解助手。请把下面的内容片段整合成一份结构化分析。"]
        lines.append("方案名：\(name.isEmpty ? "（未命名）" : name)")
        lines.append("内容片段：")
        for segment in segments { lines.append("- [\(segment.kind.displayName)] \(segment.content)") }
        lines.append("请严格只输出一个 JSON 对象，不要其他文字，格式：")
        lines.append("{\"title\":\"标题\",\"summary\":\"综合描述60到120字\",\"tags\":[\"标签1\",\"标签2\"],\"seoKeywords\":[\"关键词1\",\"关键词2\"]}")
        return lines.joined(separator: "\n")
    }

    private static func parseAnalysis(from raw: String) -> MultimodalStudioAnalysis? {
        var text = raw.replacingOccurrences(of: "```json", with: "")
        text = text.replacingOccurrences(of: "```", with: "")
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"), start < end else { return nil }
        guard let data = String(text[start...end]).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let title = obj["title"] as? String ?? ""
        let summary = obj["summary"] as? String ?? ""
        let tags = MultimodalStudioCore.stringArray(obj["tags"])
        let seo = MultimodalStudioCore.stringArray(obj["seoKeywords"])
        guard !title.isEmpty || !summary.isEmpty else { return nil }
        return MultimodalStudioAnalysis(
            title: String(title.prefix(60)), summary: String(summary.prefix(600)),
            tags: Array(tags.prefix(12)), seoKeywords: Array(seo.prefix(12)), origin: "ai"
        )
    }

    private static func stringArray(_ value: Any?) -> [String] {
        if let arr = value as? [String] { return arr }
        if let str = value as? String {
            return str.split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return []
    }

    // MARK: - 本地降级分析

    private static func localAnalysis(name: String, segments: [MultimodalStudioSegment]) -> MultimodalStudioAnalysis {
        let joined = segments.map { $0.content }.joined(separator: " ")
        var tags: [String] = []
        let mapping: [(String, String)] = [
            ("旅行", "旅行"), ("travel", "旅行"), ("风景", "风景"), ("美食", "美食"), ("food", "美食"),
            ("科技", "科技"), ("AI", "AI"), ("代码", "编程"), ("编程", "编程"), ("设计", "设计"),
            ("音乐", "音乐"), ("音频", "音频"), ("播客", "播客"), ("健身", "健身"), ("运动", "运动"),
            ("健康", "健康"), ("学习", "教育"), ("教程", "教程"), ("教育", "教育"), ("摄影", "摄影")
        ]
        for (keyword, tag) in mapping where joined.localizedCaseInsensitiveContains(keyword) {
            if !tags.contains(tag) { tags.append(tag) }
        }
        let kinds = Set(segments.map { $0.kind })
        if kinds.contains(.imageLink) { tags.append("图文") }
        if kinds.contains(.audioNote) { tags.append("音频") }
        if kinds.contains(.text) { tags.append("文本") }
        if tags.isEmpty { tags = ["多模态", "内容理解", "工作台"] }
        let title = name.isEmpty ? (segments.first?.content ?? "未命名方案") : name
        let preview = joined.isEmpty ? "（空内容）" : String(joined.prefix(100))
        let summary = "本地综合分析（离线降级）：共整合 \(segments.count) 个内容片段，主题围绕「\(title)」。内容摘要：\(preview)。网络恢复后可重新生成 AI 版本。"
        return MultimodalStudioAnalysis(
            title: String(title.prefix(60)), summary: summary,
            tags: Array(tags.prefix(12)), seoKeywords: Array(tags.map { $0 + " 指南" }.prefix(12)), origin: "local"
        )
    }

    // MARK: - 持久化与演示数据

    private func persistBriefs() {
        if let data = try? JSONEncoder().encode(briefs) { defaults.set(data, forKey: Self.briefsKey) }
    }

    private func persistDraft() {
        let draft = MultimodalStudioDraft(name: draftName, segments: draftSegments)
        if let data = try? JSONEncoder().encode(draft) { defaults.set(data, forKey: Self.draftKey) }
    }

    private static func demoSegments() -> [MultimodalStudioSegment] {
        [
            MultimodalStudioSegment(id: UUID(), kind: .text, content: "周末去海边旅行，拍了很多日落照片，还录了一段海浪的声音。"),
            MultimodalStudioSegment(id: UUID(), kind: .imageLink, content: "https://example.com/photos/sunset.jpg （演示图片链接）"),
            MultimodalStudioSegment(id: UUID(), kind: .audioNote, content: "音频片段 00:12：海浪声与远处孩子的笑声，适合做 vlog 片头。")
        ]
    }

    private static func demoBriefs() -> [MultimodalStudioBrief] {
        let analysis = MultimodalStudioAnalysis(
            title: "海边日落旅行 vlog", summary: "本地示例分析：整合文字、图片链接与音频片段，主题为海边旅行与日落摄影。",
            tags: ["旅行", "摄影", "音频"], seoKeywords: ["旅行 vlog", "日落摄影", "海边攻略"], origin: "local"
        )
        return [MultimodalStudioBrief(id: UUID(), name: "海边日落旅行", segments: demoSegments(), analysis: analysis, createdAt: Date())]
    }
}
