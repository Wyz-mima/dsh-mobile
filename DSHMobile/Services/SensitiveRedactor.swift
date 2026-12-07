import Foundation

// MARK: - 发送前敏感信息打码
// 纯正则、无状态、可在任意线程调用（不碰 UI、不碰 Shared 可变状态）。
// 接入点：ChatViewModel.enqueue(_:) 在 trim 之后、入队之前调用 redact。
enum SensitiveRedactor {
    struct Rule: Identifiable, Hashable {
        let id: String
        let label: String
        let pattern: String
        let template: String
    }

    struct Result {
        var text: String
        var matchedCategories: [String]
    }

    // ICU 正则（NSRegularExpression 支持 (?<!...) 后顾与 (?i) 内联开关）
    static let rules: [Rule] = [
        Rule(id: "phone", label: "手机号",
             pattern: #"(?<!\d)1[3-9]\d{9}(?!\d)"#,
             template: "[手机号已隐藏]"),
        Rule(id: "email", label: "邮箱",
             pattern: #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#,
             template: "[邮箱已隐藏]"),
        Rule(id: "idcard", label: "身份证",
             pattern: #"(?<!\d)\d{17}[\dXx](?!\d)"#,
             template: "[身份证已隐藏]"),
        Rule(id: "apikey", label: "API Key / Token",
             pattern: #"(?i)(sk-[A-Za-z0-9_\-]{16,}|(api[_-]?key|token|secret)\s*[:=]\s*["']?[A-Za-z0-9._\-]{16,})"#,
             template: "[密钥已隐藏]")
    ]

    /// enabled 为 nil 表示启用全部规则；传入集合则只启用集合内规则。
    @discardableResult
    static func redact(_ text: String, enabled: Set<String>? = nil) -> Result {
        var output = text
        var hits: [String] = []
        let active = rules.filter { enabled?.contains($0.id) ?? true }

        for rule in active {
            guard let regex = try? NSRegularExpression(pattern: rule.pattern) else { continue }
            let matches = regex.matches(in: output, range: NSRange(location: 0, length: (output as NSString).length))
            guard !matches.isEmpty else { continue }
            hits.append(rule.label)
            // 从后往前替换，避免前面的替换改变后面匹配的 location
            for match in matches.reversed() {
                output = (output as NSString).replacingCharacters(in: match.range, with: rule.template)
            }
        }
        return Result(text: output, matchedCategories: hits)
    }
}
