import Foundation

// 本地轻量上下文压缩：不调用任何 API，纯字符串处理。
// 超限早期消息折叠成一条摘要消息；system + 最近 N 条原文原样保留。
// Swift 5.9 / iOS 17，可直接编译。
enum ContextCompressor {

    struct Result {
        let summary: String?
        let kept: [ChatMessage]
    }

    /// - Parameters:
    ///   - messages: 已经过滤好的可回喂消息（user / 非空 assistant）
    ///   - maxMessages: 保留的最近原文条数（对应 AppSettings.maxContext）
    ///   - previewChars: 每条早期消息取前多少字
    ///   - maxSummaryChars: 摘要总字符上限，防止摘要本身撑爆上下文
    static func assemble(
        _ messages: [ChatMessage],
        maxMessages: Int,
        previewChars: Int = 60,
        maxSummaryChars: Int = 1_200
    ) -> Result {
        guard maxMessages > 0 else { return Result(summary: nil, kept: []) }
        guard messages.count > maxMessages else { return Result(summary: nil, kept: messages) }

        let overflow = messages.count - maxMessages
        let early = Array(messages.prefix(overflow))
        let kept = Array(messages.suffix(maxMessages))
        let text = summarize(early, previewChars: previewChars, maxChars: maxSummaryChars)
        return Result(summary: text.isEmpty ? nil : text, kept: kept)
    }

    /// 角色标记 + 每条前若干字 + 工具名线索，拼成一条结构化摘要。
    static func summarize(
        _ messages: [ChatMessage],
        previewChars: Int = 60,
        maxChars: Int = 1_200
    ) -> String {
        guard !messages.isEmpty else { return "" }

        let preview = max(12, previewChars)          // 太短没有信息量
        let header = "【历史摘要 · 早期 \(messages.count) 条已折叠，仅保留要点，细节不可见】"
        let budget = max(0, maxChars - header.count - 1)

        var lines: [String] = []
        var used = 0
        for (offset, m) in messages.enumerated() {
            let mark: String
            switch m.role {
            case "user":      mark = "用户"
            case "assistant": mark = "助手"
            case "tool":      mark = "工具"
            case "system":    mark = "系统"
            default:          mark = m.role
            }

            // 折叠换行，避免长日志 / base64 把摘要撑爆
            var body = m.content
                .replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if body.count > preview { body = String(body.prefix(preview)) + "…" }
            guard !body.isEmpty else { continue }

            let names = m.traces.map(\.name).filter { !$0.isEmpty }
            let hint = names.isEmpty ? "" : "（工具：\(names.prefix(3).joined(separator: "、"))）"
            let line = "\(offset + 1). [\(mark)] \(body)\(hint)"
            guard used + line.count + 1 <= budget else { break }
            lines.append(line)
            used += line.count + 1
        }

        guard !lines.isEmpty else { return "" }
        return header + "\n" + lines.joined(separator: "\n")
    }
}
