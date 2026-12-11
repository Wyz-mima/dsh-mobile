import Foundation

// MARK: - 枚举

enum TCDParameterType: String, Codable, CaseIterable, Identifiable {
    case string
    case number
    case integer
    case boolean
    case array
    case object

    var id: String { rawValue }
    var label: String { rawValue }
}

enum TCDValidationError: Error, LocalizedError {
    case missingRequired(String)
    case typeMismatch(String, String)
    case enumMismatch(String, [String])
    case importFailed

    var errorDescription: String? {
        switch self {
        case .missingRequired(let name):
            return "缺少必填参数「\(name)」"
        case .typeMismatch(let name, let type):
            return "参数「\(name)」应为 \(type) 类型"
        case .enumMismatch(let name, let values):
            return "参数「\(name)」必须是：\(values.joined(separator: " / "))"
        case .importFailed:
            return "JSON 解析失败"
        }
    }
}

// MARK: - 数据模型

struct TCDParameter: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String = ""
    var type: TCDParameterType = .string
    var isRequired: Bool = false
    var desc: String = ""
    var enumValues: [String] = []
}

struct TCDTool: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String = ""
    var desc: String = ""
    var parameters: [TCDParameter] = []
    var mockReturn: String = "{}"
    var callCount: Int = 0
}

struct TCDCallRecord: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var toolID: UUID
    var toolName: String
    var arguments: [String: String]
    var result: String
    var duration: Double
    var success: Bool
    var errorMessage: String
    var timestamp: Date
}

// MARK: - 参数校验

enum TCDValidator {
    static func validate(tool: TCDTool, arguments: [String: String]) -> [String] {
        var errors: [String] = []
        for p in tool.parameters where !p.name.isEmpty {
            let raw = arguments[p.name] ?? ""
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty {
                if p.isRequired { errors.append("缺少必填参数「\(p.name)」") }
                continue
            }
            if !p.enumValues.isEmpty && !p.enumValues.contains(value) {
                errors.append("参数「\(p.name)」必须是：\(p.enumValues.joined(separator: " / "))")
            }
            switch p.type {
            case .string:
                break
            case .integer:
                if Int(value) == nil { errors.append("参数「\(p.name)」应为整数") }
            case .number:
                if Double(value) == nil { errors.append("参数「\(p.name)」应为数字") }
            case .boolean:
                let ok = ["true", "false", "1", "0", "yes", "no"].contains(value.lowercased())
                if !ok { errors.append("参数「\(p.name)」应为布尔值(true/false)") }
            case .array:
                if !(value.hasPrefix("[") && value.hasSuffix("]")) {
                    errors.append("参数「\(p.name)」应为数组，如 [1,2]")
                }
            case .object:
                if !(value.hasPrefix("{") && value.hasSuffix("}")) {
                    errors.append("参数「\(p.name)」应为对象，如 {\"k\":1}")
                }
            }
        }
        return errors
    }
}

// MARK: - OpenAI Tools JSON 生成

enum TCDJSONExporter {
    static func toolsJSON(_ tools: [TCDTool]) -> String {
        var array: [[String: Any]] = []
        for tool in tools {
            var properties: [String: Any] = [:]
            var required: [String] = []
            for p in tool.parameters where !p.name.isEmpty {
                var prop: [String: Any] = [
                    "type": p.type.rawValue,
                    "description": p.desc
                ]
                if !p.enumValues.isEmpty { prop["enum"] = p.enumValues }
                properties[p.name] = prop
                if p.isRequired { required.append(p.name) }
            }
            var parameters: [String: Any] = [
                "type": "object",
                "properties": properties
            ]
            if !required.isEmpty { parameters["required"] = required }
            let function: [String: Any] = [
                "name": tool.name,
                "description": tool.desc,
                "parameters": parameters
            ]
            array.append(["type": "function", "function": function])
        }
        guard let data = try? JSONSerialization.data(
            withJSONObject: array,
            options: [.prettyPrinted, .sortedKeys]
        ) else {
            return "[]"
        }
        return String(data: data, encoding: .utf8) ?? "[]"
    }
}

// MARK: - 工具库导入导出

enum TCDLibraryIO {
    struct File: Codable {
        var version: Int = 1
        var tools: [TCDTool] = []
    }

    static func exportJSON(_ tools: [TCDTool]) -> String {
        let file = File(version: 1, tools: tools)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(file) else { return "{}" }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func importJSON(_ text: String) -> Result<[TCDTool], Error> {
        guard let data = text.data(using: .utf8) else {
            return .failure(TCDValidationError.importFailed)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return .success(try decoder.decode(File.self, from: data).tools)
        } catch {
            do {
                return .success(try decoder.decode([TCDTool].self, from: data))
            } catch {
                return .failure(error)
            }
        }
    }
}

// MARK: - System Prompt 生成

enum TCDPromptGenerator {
    static func systemPrompt(_ tools: [TCDTool]) -> String {
        var lines: [String] = []
        lines.append("你是一名可以调用工具的 AI 助手。根据用户意图，从下方工具列表中选择合适工具，并以 JSON 输出工具名与参数。")
        lines.append("")
        lines.append("## 可用工具")
        for tool in tools {
            lines.append("")
            lines.append("### \(tool.name)")
            lines.append(tool.desc.isEmpty ? "（无描述）" : tool.desc)
            if !tool.parameters.isEmpty {
                lines.append("参数：")
                for p in tool.parameters where !p.name.isEmpty {
                    let req = p.isRequired ? "必填" : "可选"
                    var line = "- \(p.name) [\(p.type.rawValue), \(req)] \(p.desc)"
                    if !p.enumValues.isEmpty {
                        line += "；可选值：\(p.enumValues.joined(separator: "/"))"
                    }
                    lines.append(line)
                }
            }
            lines.append("返回示例：\(tool.mockReturn)")
        }
        lines.append("")
        lines.append("若参数缺失或不合法，请先向用户询问，不要臆造参数。")
        return lines.joined(separator: "\n")
    }
}

// MARK: - 模拟引擎

enum TCDMockEngine {
    static func render(_ template: String, arguments: [String: String]) -> String {
        var out = template
        for (key, value) in arguments {
            out = out.replacingOccurrences(of: "{{\(key)}}", with: value)
        }
        return out
    }

    static func duration() -> Double { Double.random(in: 0.05...0.9) }
}

// MARK: - Store

@MainActor
final class TCDStore: ObservableObject {
    @Published var tools: [TCDTool]
    @Published var records: [TCDCallRecord] = []
    @Published var searchText: String = ""

    init(tools: [TCDTool]? = nil) {
        self.tools = tools ?? TCDStore.builtIns()
    }

    var filteredTools: [TCDTool] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return tools }
        return tools.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.desc.localizedCaseInsensitiveContains(q)
        }
    }

    func upsertTool(_ tool: TCDTool) {
        if let i = tools.firstIndex(where: { $0.id == tool.id }) {
            tools[i] = tool
        } else {
            tools.append(tool)
        }
    }

    func deleteTool(id: UUID) { tools.removeAll { $0.id == id } }
    func replaceTools(_ newTools: [TCDTool]) { tools = newTools }
    func clearRecords() { records.removeAll() }

    func callCount(for id: UUID) -> Int {
        records.filter { $0.toolID == id }.count
    }

    @discardableResult
    func simulate(tool: TCDTool, arguments: [String: String]) -> TCDCallRecord {
        let errors = TCDValidator.validate(tool: tool, arguments: arguments)
        let success = errors.isEmpty
        let result = success
            ? TCDMockEngine.render(tool.mockReturn, arguments: arguments)
            : "校验失败：" + errors.joined(separator: "；")
        let record = TCDCallRecord(
            toolID: tool.id,
            toolName: tool.name,
            arguments: arguments,
            result: result,
            duration: TCDMockEngine.duration(),
            success: success,
            errorMessage: errors.joined(separator: "；"),
            timestamp: Date()
        )
        var updated = tool
        updated.callCount += 1
        upsertTool(updated)
        records.insert(record, at: 0)
        return record
    }

    static func builtIns() -> [TCDTool] {
        func p(_ n: String, _ t: TCDParameterType, _ r: Bool, _ d: String, _ e: [String] = []) -> TCDParameter {
            TCDParameter(name: n, type: t, isRequired: r, desc: d, enumValues: e)
        }
        return [
            TCDTool(name: "get_weather", desc: "查询指定城市的天气情况", parameters: [
                p("city", .string, true, "城市名称，例如 北京"),
                p("unit", .string, false, "温度单位", ["celsius", "fahrenheit"])
            ], mockReturn: "{\"city\":\"{{city}}\",\"temperature\":26,\"unit\":\"{{unit}}\",\"condition\":\"晴\"}"),
            TCDTool(name: "web_search", desc: "在互联网上搜索网页信息", parameters: [
                p("query", .string, true, "搜索关键词"),
                p("limit", .integer, false, "返回结果数量")
            ], mockReturn: "{\"query\":\"{{query}}\",\"results\":[{\"title\":\"示例结果\",\"url\":\"https://example.com\"}]}"),
            TCDTool(name: "calculator", desc: "计算数学表达式", parameters: [
                p("expression", .string, true, "表达式，例如 2+3*4")
            ], mockReturn: "{\"expression\":\"{{expression}}\",\"value\":14}"),
            TCDTool(name: "translate_text", desc: "将文本翻译为目标语言", parameters: [
                p("text", .string, true, "待翻译文本"),
                p("target_lang", .string, true, "目标语言", ["zh", "en", "ja", "fr"])
            ], mockReturn: "{\"source\":\"{{text}}\",\"lang\":\"{{target_lang}}\",\"translated\":\"[模拟翻译]\"}"),
            TCDTool(name: "calendar_events", desc: "查询指定日期的日程安排", parameters: [
                p("date", .string, true, "日期，格式 YYYY-MM-DD")
            ], mockReturn: "{\"date\":\"{{date}}\",\"events\":[{\"title\":\"团队会议\",\"time\":\"10:00\"}]}"),
            TCDTool(name: "send_email", desc: "发送一封电子邮件（仅模拟，不真实发送）", parameters: [
                p("to", .string, true, "收件人邮箱"),
                p("subject", .string, true, "邮件主题"),
                p("body", .string, true, "邮件正文")
            ], mockReturn: "{\"to\":\"{{to}}\",\"subject\":\"{{subject}}\",\"status\":\"queued\"}"),
            TCDTool(name: "stock_quote", desc: "查询股票实时行情", parameters: [
                p("symbol", .string, true, "股票代码，例如 AAPL")
            ], mockReturn: "{\"symbol\":\"{{symbol}}\",\"price\":188.52,\"change\":1.24}")
        ]
    }
}
