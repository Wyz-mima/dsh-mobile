import Foundation
import UIKit

// ============================================================================
// DeveloperToolboxCore.swift
// DSHMobile · 开发者工具箱核心逻辑（JSON / 正则 / Base64 / 时间戳）
//
// 兼容性说明：
// - 只用 Foundation + UIKit，无任何第三方依赖，也不使用 iOS 26 API，
//   因此不需要 #if compiler(>=6.2) / #available(iOS 26, *) 双保护。
// - 等宽字体一律使用 UIFont.monospacedSystemFont(ofSize:weight:)。
// - 正则替换一律使用 NSRegularExpression.replaceMatches(in:options:range:withTemplate:)，
//   不使用 replacementString(for:in:offset:template:)。
// - 所有构造/工厂调用均显式传参并按声明顺序书写，不依赖默认参数省略。
// ============================================================================

// MARK: - 1. JSON 工具

struct DTJSONResult {
    let isValid: Bool
    let output: String
    let errorMessage: String?
    let lineCount: Int
    let charCount: Int
}

extension DTJSONResult {
    static let empty = DTJSONResult(isValid: false, output: "", errorMessage: nil,
                                    lineCount: 0, charCount: 0)
}

enum DTJSON {
    static func beautify(_ input: String, sortKeys: Bool) -> DTJSONResult {
        transform(input, pretty: true, sortKeys: sortKeys)
    }

    static func compact(_ input: String) -> DTJSONResult {
        transform(input, pretty: false, sortKeys: false)
    }

    static func validate(_ input: String) -> DTJSONResult {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DTJSONResult(isValid: false, output: "", errorMessage: "输入为空",
                                lineCount: 0, charCount: 0)
        }
        guard let data = trimmed.data(using: .utf8) else {
            return DTJSONResult(isValid: false, output: "", errorMessage: "UTF-8 编码失败",
                                lineCount: 0, charCount: 0)
        }
        do {
            _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            return DTJSONResult(isValid: true, output: "校验通过：合法 JSON", errorMessage: nil,
                                lineCount: lineCount(of: trimmed), charCount: trimmed.count)
        } catch {
            return failure(error, input: trimmed)
        }
    }

    private static func transform(_ input: String, pretty: Bool, sortKeys: Bool) -> DTJSONResult {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DTJSONResult(isValid: false, output: "", errorMessage: "输入为空",
                                lineCount: 0, charCount: 0)
        }
        guard let data = trimmed.data(using: .utf8) else {
            return DTJSONResult(isValid: false, output: "", errorMessage: "UTF-8 编码失败",
                                lineCount: 0, charCount: 0)
        }
        do {
            let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            var options: JSONSerialization.WritingOptions = [.withoutEscapingSlashes, .fragmentsAllowed]
            if pretty {
                options.insert(.prettyPrinted)
                if sortKeys { options.insert(.sortedKeys) }
            }
            let outputData = try JSONSerialization.data(withJSONObject: object, options: options)
            let output = String(decoding: outputData, as: UTF8.self)
            return DTJSONResult(isValid: true, output: output, errorMessage: nil,
                                lineCount: lineCount(of: output), charCount: output.count)
        } catch {
            return failure(error, input: trimmed)
        }
    }

    /// 从 NSError 的调试描述里尽力提取 "character N"，换算成行列，给出可读报错。
    private static func failure(_ error: Error, input: String) -> DTJSONResult {
        let nsError = error as NSError
        var detail = nsError.localizedDescription
        if let debug = nsError.userInfo[NSDebugDescriptionErrorKey] as? String, !debug.isEmpty {
            detail = debug
        }
        var message = detail
        let pattern = "character (\\d+)"
        if let regex = try? NSRegularExpression(pattern: pattern, options: []),
           let match = regex.firstMatch(in: detail, options: [],
                                        range: NSRange(location: 0, length: (detail as NSString).length)),
           match.numberOfRanges > 1,
           let offset = Int((detail as NSString).substring(with: match.range(at: 1))) {
            let location = lineColumn(at: offset, in: input)
            message = "第 \(location.line) 行 第 \(location.column) 列：\(detail)"
        }
        return DTJSONResult(isValid: false, output: "", errorMessage: message,
                            lineCount: 0, charCount: 0)
    }

    private static func lineColumn(at offset: Int, in text: String) -> (line: Int, column: Int) {
        let ns = text as NSString
        let clamped = max(0, min(offset, ns.length))
        var line = 1
        var lineStart = 0
        for index in 0..<clamped where ns.character(at: index) == 10 {
            line += 1
            lineStart = index + 1
        }
        return (line, clamped - lineStart + 1)
    }

    private static func lineCount(of text: String) -> Int {
        text.isEmpty ? 0 : text.split(separator: "\n", omittingEmptySubsequences: false).count
    }
}

// MARK: - 2. 正则工具

struct DTRegexFlags {
    var caseInsensitive: Bool
    var multiline: Bool
    var dotMatchesNewline: Bool
    var allowComments: Bool

    static let standard = DTRegexFlags(caseInsensitive: false, multiline: false,
                                        dotMatchesNewline: false, allowComments: false)

    var options: NSRegularExpression.Options {
        var result: NSRegularExpression.Options = []
        if caseInsensitive { result.insert(.caseInsensitive) }
        if multiline { result.insert(.anchorsMatchLines) }
        if dotMatchesNewline { result.insert(.dotMatchesLineSeparators) }
        if allowComments { result.insert(.allowCommentsAndWhitespace) }
        return result
    }
}

struct DTMatch: Identifiable {
    let id: Int
    let range: NSRange
    let text: String
    let groups: [String]
}

struct DTRegexOutcome {
    let matches: [DTMatch]
    let error: String?
    let highlighted: AttributedString
}

enum DTRegex {
    static func evaluate(pattern: String, flags: DTRegexFlags, text: String) -> DTRegexOutcome {
        switch compile(pattern: pattern, flags: flags) {
        case .failure(let message):
            return DTRegexOutcome(matches: [], error: message, highlighted: plain(text))
        case .success(let regex):
            let ns = text as NSString
            let fullRange = NSRange(location: 0, length: ns.length)
            let rawMatches = regex.matches(in: text, options: [], range: fullRange)

            var matches: [DTMatch] = []
            matches.reserveCapacity(rawMatches.count)
            for (index, raw) in rawMatches.enumerated() {
                var groups: [String] = []
                if raw.numberOfRanges > 1 {
                    groups.reserveCapacity(raw.numberOfRanges - 1)
                    for groupIndex in 1..<raw.numberOfRanges {
                        let groupRange = raw.range(at: groupIndex)
                        if groupRange.location == NSNotFound {
                            groups.append("（未参与）")
                        } else {
                            groups.append(ns.substring(with: groupRange))
                        }
                    }
                }
                let match = DTMatch(id: index,
                                    range: raw.range,
                                    text: ns.substring(with: raw.range),
                                    groups: groups)
                matches.append(match)
            }
            return DTRegexOutcome(matches: matches, error: nil,
                                  highlighted: highlight(text: text, rawMatches: rawMatches))
        }
    }

    /// 唯一替换入口：NSRegularExpression.replaceMatches，避开 NSString 同名陷阱 API。
    static func replace(pattern: String, flags: DTRegexFlags, text: String, template: String) -> String {
        switch compile(pattern: pattern, flags: flags) {
        case .failure:
            return text
        case .success(let regex):
            let mutable = NSMutableString(string: text)
            regex.replaceMatches(in: mutable,
                                 options: [],
                                 range: NSRange(location: 0, length: mutable.length),
                                 withTemplate: template)
            return mutable as String
        }
    }

    private enum RegexCompileResult {
        case success(NSRegularExpression)
        case failure(String)
    }

    private static func compile(pattern: String, flags: DTRegexFlags) -> RegexCompileResult {
        guard !pattern.isEmpty else { return .failure("正则表达式为空") }
        do {
            let regex = try NSRegularExpression(pattern: pattern, options: flags.options)
            return .success(regex)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private static func plain(_ text: String) -> AttributedString {
        let attributed = NSMutableAttributedString(string: text)
        attributed.addAttribute(.font,
                                value: UIFont.monospacedSystemFont(ofSize: 13, weight: .regular),
                                range: NSRange(location: 0, length: (text as NSString).length))
        return AttributedString(attributed)
    }

    private static func highlight(text: String, rawMatches: [NSTextCheckingResult]) -> AttributedString {
        let attributed = NSMutableAttributedString(string: text)
        let fullRange = NSRange(location: 0, length: (text as NSString).length)
        attributed.addAttribute(.font,
                                value: UIFont.monospacedSystemFont(ofSize: 13, weight: .regular),
                                range: fullRange)
        attributed.addAttribute(.foregroundColor, value: UIColor.label, range: fullRange)

        for raw in rawMatches {
            attributed.addAttribute(.backgroundColor,
                                    value: UIColor.systemYellow.withAlphaComponent(0.35),
                                    range: raw.range)
            attributed.addAttribute(.foregroundColor, value: UIColor.systemOrange, range: raw.range)
            if raw.numberOfRanges > 1 {
                for groupIndex in 1..<raw.numberOfRanges {
                    let groupRange = raw.range(at: groupIndex)
                    if groupRange.location != NSNotFound, groupRange.length > 0 {
                        attributed.addAttribute(.underlineStyle,
                                                value: NSNumber(value: NSUnderlineStyle.single.rawValue),
                                                range: groupRange)
                    }
                }
            }
        }
        return AttributedString(attributed)
    }
}

// MARK: - 3. Base64 工具

struct DTBase64Outcome {
    let output: String
    let isBinary: Bool
    let errorMessage: String?
}

enum DTBase64 {
    static func encode(_ text: String) -> DTBase64Outcome {
        let encoded = Data(text.utf8).base64EncodedString()
        return DTBase64Outcome(output: encoded, isBinary: false, errorMessage: nil)
    }

    static func decode(_ text: String) -> DTBase64Outcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DTBase64Outcome(output: "", isBinary: false, errorMessage: "输入为空")
        }
        guard let data = Data(base64Encoded: trimmed, options: []) else {
            return DTBase64Outcome(output: "", isBinary: false, errorMessage: "不是合法的 Base64 字符串")
        }
        if let decoded = String(data: data, encoding: .utf8) {
            return DTBase64Outcome(output: decoded, isBinary: false, errorMessage: nil)
        }
        let hex = data.map { String(format: "%02X", Int($0)) }.joined()
        return DTBase64Outcome(output: hex, isBinary: true, errorMessage: nil)
    }
}

// MARK: - 4. 时间戳工具

struct DTTimestampResult {
    let primary: String
    let secondary: String
    let errorMessage: String?
}

enum DTTimestamp {
    static func fromTimestamp(_ input: String) -> DTTimestampResult {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(trimmed), value.isFinite else {
            return DTTimestampResult(primary: "", secondary: "", errorMessage: "请输入数字时间戳")
        }
        guard abs(value) < 1e15 else {
            return DTTimestampResult(primary: "", secondary: "", errorMessage: "数值超出可表示范围")
        }
        let isMilliseconds = abs(value) >= 1e11
        let seconds = isMilliseconds ? value / 1000.0 : value
        let date = Date(timeIntervalSince1970: seconds)
        let utcZone = TimeZone(identifier: "UTC") ?? TimeZone.current
        let unit = isMilliseconds ? "毫秒" : "秒"
        return DTTimestampResult(
            primary: format(date: date, timeZone: .current),
            secondary: "UTC \(format(date: date, timeZone: utcZone)) · 按\(unit)解析",
            errorMessage: nil
        )
    }

    static func fromDate(_ input: String) -> DTTimestampResult {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DTTimestampResult(primary: "", secondary: "",
                                     errorMessage: "请输入日期，如 2026-12-08 12:00:00")
        }
        guard let date = makeFormatter(timeZone: .current).date(from: trimmed) else {
            return DTTimestampResult(primary: "", secondary: "",
                                     errorMessage: "日期格式不匹配 yyyy-MM-dd HH:mm:ss")
        }
        let seconds = Int64(date.timeIntervalSince1970.rounded())
        return DTTimestampResult(primary: "\(seconds * 1000)", secondary: "秒：\(seconds)",
                                 errorMessage: nil)
    }

    static func nowMilliseconds() -> String {
        String(Int64(Date().timeIntervalSince1970 * 1000))
    }

    private static func makeFormatter(timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        return formatter
    }

    private static func format(date: Date, timeZone: TimeZone) -> String {
        makeFormatter(timeZone: timeZone).string(from: date)
    }
}
