import Foundation
#if canImport(UIKit)
import UIKit
#endif

enum SchemaBuilderFieldType: String, Codable, CaseIterable, Identifiable, Hashable {
    case string, integer, number, boolean, array, object
    var id: String { rawValue }
}

struct SchemaBuilderField: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var type: SchemaBuilderFieldType = .string
    var isRequired = false
    var desc = ""
    var enumValues: [String] = []
    var defaultValue = ""
    var children: [SchemaBuilderField] = []
}

enum SchemaBuilderJSONValue: Codable {
    case string(String), number(Double), bool(Bool), null
    case array([SchemaBuilderJSONValue]), object([String: SchemaBuilderJSONValue])
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Double.self) { self = .number(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([SchemaBuilderJSONValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: SchemaBuilderJSONValue].self) { self = .object(v); return }
        throw DecodingError.typeMismatch(SchemaBuilderJSONValue.self, .init(codingPath: c.codingPath, debugDescription: "unsupported JSON"))
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .null: try c.encodeNil()
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
    var display: String {
        switch self {
        case .string(let v): return v
        case .number(let v): return v.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0f", v) : String(v)
        case .bool(let v): return v ? "true" : "false"
        case .null: return "null"
        case .array: return "[...]"
        case .object: return "{...}"
        }
    }
}

private func sbCoerce(_ raw: String, to type: SchemaBuilderFieldType) -> SchemaBuilderJSONValue? {
    switch type {
    case .string: return .string(raw)
    case .integer: guard let v = Int(raw) else { return nil }; return .number(Double(v))
    case .number: guard let v = Double(raw) else { return nil }; return .number(v)
    case .boolean: return .bool(raw.lowercased() == "true" || raw == "1")
    case .array, .object:
        guard let d = raw.data(using: .utf8), let v = try? JSONDecoder().decode(SchemaBuilderJSONValue.self, from: d) else { return nil }
        return v
    }
}

enum SchemaBuilderGenerator {
    static func schema(_ fields: [SchemaBuilderField]) -> SchemaBuilderJSONValue {
        var props: [String: SchemaBuilderJSONValue] = [:]
        var req: [SchemaBuilderJSONValue] = []
        for f in fields {
            props[f.name.isEmpty ? "unnamed" : f.name] = property(f)
            if f.isRequired { req.append(.string(f.name)) }
        }
        var root: [String: SchemaBuilderJSONValue] = ["$schema": .string("https://json-schema.org/draft/2020-12/schema"), "type": .string("object"), "properties": .object(props)]
        if !req.isEmpty { root["required"] = .array(req) }
        return .object(root)
    }
    static func property(_ f: SchemaBuilderField) -> SchemaBuilderJSONValue {
        var p: [String: SchemaBuilderJSONValue] = [:]
        switch f.type {
        case .string, .integer, .number, .boolean: p["type"] = .string(f.type.rawValue)
        case .object:
            p["type"] = .string("object")
            let c = children(f.children); p["properties"] = .object(c.0)
            if !c.1.isEmpty { p["required"] = .array(c.1) }
        case .array:
            p["type"] = .string("array")
            if f.children.isEmpty { p["items"] = .object(["type": .string("string")]) }
            else {
                let c = children(f.children)
                var item: [String: SchemaBuilderJSONValue] = ["type": .string("object"), "properties": .object(c.0)]
                if !c.1.isEmpty { item["required"] = .array(c.1) }
                p["items"] = .object(item)
            }
        }
        if !f.desc.isEmpty { p["description"] = .string(f.desc) }
        let e = f.enumValues.compactMap { sbCoerce($0, to: f.type) }
        if !e.isEmpty { p["enum"] = .array(e) }
        if let d = sbCoerce(f.defaultValue, to: f.type) { p["default"] = d }
        return .object(p)
    }
    private static func children(_ list: [SchemaBuilderField]) -> ([String: SchemaBuilderJSONValue], [SchemaBuilderJSONValue]) {
        var p: [String: SchemaBuilderJSONValue] = [:]; var r: [SchemaBuilderJSONValue] = []
        for f in list {
            let k = f.name.isEmpty ? "unnamed" : f.name
            p[k] = property(f)
            if f.isRequired { r.append(.string(k)) }
        }
        return (p, r)
    }
    static func pretty(_ value: SchemaBuilderJSONValue) -> String {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let d = try? enc.encode(value), let s = String(data: d, encoding: .utf8) else { return "{}" }
        return s
    }
    static func prompt(_ fields: [SchemaBuilderField]) -> String {
        let s = pretty(schema(fields))
        return """
        请严格按以下 JSON Schema 输出，只输出 JSON 本身，不要解释或 Markdown 代码块。
        \(s)
        字段类型、必填项与枚举取值必须与 Schema 完全一致。
        """
    }
    static func sample(_ fields: [SchemaBuilderField]) -> String {
        func val(_ f: SchemaBuilderField) -> SchemaBuilderJSONValue {
            if let d = sbCoerce(f.defaultValue, to: f.type) { return d }
            switch f.type {
            case .string: return .string(f.enumValues.first ?? "示例")
            case .integer: return .number(1)
            case .number: return .number(1.5)
            case .boolean: return .bool(true)
            case .array: return f.children.isEmpty ? .array([.string("示例")]) : .array([obj(f.children)])
            case .object: return obj(f.children)
            }
        }
        func obj(_ list: [SchemaBuilderField]) -> SchemaBuilderJSONValue {
            var d: [String: SchemaBuilderJSONValue] = [:]
            for f in list { d[f.name.isEmpty ? "unnamed" : f.name] = val(f) }
            return .object(d)
        }
        return pretty(obj(fields))
    }
}

enum SchemaBuilderTypeSpec: Decodable {
    case one(String), many([String])
    var first: String { switch self { case .one(let s): return s; case .many(let a): return a.first ?? "string" } }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { self = .one(s); return }
        if let a = try? c.decode([String].self) { self = .many(a); return }
        throw DecodingError.typeMismatch(SchemaBuilderTypeSpec.self, .init(codingPath: c.codingPath, debugDescription: "type 错误"))
    }
}

final class SchemaBuilderImportedProperty: Decodable {
    var type: SchemaBuilderTypeSpec?
    var description: String?
    var enums: [SchemaBuilderJSONValue]?
    var defaultValue: SchemaBuilderJSONValue?
    var items: SchemaBuilderImportedProperty?
    var properties: [String: SchemaBuilderImportedProperty]?
    var required: [String]?
    enum CodingKeys: String, CodingKey { case type, description, items, properties, required; case enums = "enum"; case defaultValue = "default" }
}

struct SchemaBuilderImportedSchema: Decodable { var properties: [String: SchemaBuilderImportedProperty]?; var required: [String]? }
enum SchemaBuilderError: LocalizedError { case badText; var errorDescription: String? { "无法读取文本" } }

enum SchemaBuilderImporter {
    static func parse(_ text: String) throws -> [SchemaBuilderField] {
        guard let data = text.data(using: .utf8) else { throw SchemaBuilderError.badText }
        let doc = try JSONDecoder().decode(SchemaBuilderImportedSchema.self, from: data)
        return kids(from: doc.properties, required: doc.required ?? [])
    }
    private static func kids(from props: [String: SchemaBuilderImportedProperty]?, required: [String]) -> [SchemaBuilderField] {
        let r = Set(required)
        return (props ?? [:]).keys.sorted().compactMap { key in
            guard let p = props?[key] else { return nil }
            let type = SchemaBuilderFieldType(rawValue: p.type?.first ?? "string") ?? .string
            var nested: [SchemaBuilderField] = []
            if type == .object { nested = self.kids(from: p.properties, required: p.required ?? []) }
            else if type == .array, let items = p.items { nested = self.kids(from: items.properties, required: items.required ?? []) }
            return SchemaBuilderField(name: key, type: type, isRequired: r.contains(key), desc: p.description ?? "",
                                      enumValues: (p.enums ?? []).map(\.display), defaultValue: p.defaultValue?.display ?? "", children: nested)
        }
    }
}

struct SchemaBuilderIssue: Identifiable, Hashable {
    let id: UUID
    let path: String
    let message: String
    init(path: String, message: String) { self.id = UUID(); self.path = path; self.message = message }
}

enum SchemaBuilderValidator {
    static func validate(_ text: String, fields: [SchemaBuilderField]) -> [SchemaBuilderIssue] {
        guard let data = text.data(using: .utf8), !text.isEmpty else { return [SchemaBuilderIssue(path: "$", message: "请输入 JSON 文本")] }
        let value: SchemaBuilderJSONValue
        do { value = try JSONDecoder().decode(SchemaBuilderJSONValue.self, from: data) }
        catch { return [SchemaBuilderIssue(path: "$", message: "JSON 解析失败：\(error.localizedDescription)")] }
        var issues: [SchemaBuilderIssue] = []
        object(value, fields, "$", &issues)
        return issues
    }
    private static func object(_ value: SchemaBuilderJSONValue, _ fields: [SchemaBuilderField], _ path: String, _ issues: inout [SchemaBuilderIssue]) {
        guard case .object(let dict) = value else { issues.append(SchemaBuilderIssue(path: path, message: "应为 object 类型")); return }
        for f in fields {
            let key = f.name.isEmpty ? "unnamed" : f.name
            let p = path + "." + key
            guard let v = dict[key] else { if f.isRequired { issues.append(SchemaBuilderIssue(path: p, message: "缺少必填字段")) }; continue }
            check(v, f, p, &issues)
        }
    }
    private static func check(_ value: SchemaBuilderJSONValue, _ f: SchemaBuilderField, _ path: String, _ issues: inout [SchemaBuilderIssue]) {
        var ok = true
        switch f.type {
        case .string: if case .string = value {} else { ok = false }
        case .integer: if case .number(let n) = value { ok = n.rounded() == n && n >= Double(Int.min) && n <= Double(Int.max) } else { ok = false }
        case .number: if case .number = value {} else { ok = false }
        case .boolean: if case .bool = value {} else { ok = false }
        case .array:
            if case .array = value {} else { ok = false }
            if ok, case .array(let arr) = value, !f.children.isEmpty { for (i, x) in arr.enumerated() { object(x, f.children, "\(path)[\(i)]", &issues) } }
        case .object:
            if case .object = value {} else { ok = false }
            if ok { object(value, f.children, path, &issues) }
        }
        if !ok { issues.append(SchemaBuilderIssue(path: path, message: "类型错误，期望 \(f.type.rawValue)")) }
        if !f.enumValues.isEmpty {
            let a = value.display
            if !f.enumValues.map({ sbCoerce($0, to: f.type)?.display ?? $0 }).contains(a) {
                issues.append(SchemaBuilderIssue(path: path, message: "值 \(a) 不在枚举范围内"))
            }
        }
    }
}

struct SchemaBuilderChatMessage: Codable { var role: String; var content: String }
struct SchemaBuilderChatRequest: Codable { var model: String; var messages: [SchemaBuilderChatMessage]; var stream: Bool }
struct SchemaBuilderChatResponse: Decodable {
    var choices: [Choice]?
    struct Choice: Decodable { var message: SchemaBuilderChatMessage? }
}

enum SchemaBuilderAIService {
    static func polish(_ text: String, name: String, type: String) async -> String {
        let fallback = local(text, name: name, type: type)
        guard var comps = URLComponents(string: "https://api.apisfreellm.com/v1/chat/completions") else { return fallback }
        comps.queryItems = [URLQueryItem(name: "key", value: "free"), URLQueryItem(name: "model", value: "free-ai")]
        guard let url = comps.url else { return fallback }
        let prompt = "润色下面的 JSON Schema 字段描述，使其清晰专业。只返回润色后的描述文本。\n字段名：\(name)\n类型：\(type)\n原描述：\(text.isEmpty ? name : text)"
        let body = SchemaBuilderChatRequest(model: "free-ai", messages: [
            SchemaBuilderChatMessage(role: "system", content: "你是 JSON Schema 文档助手。"),
            SchemaBuilderChatMessage(role: "user", content: prompt)
        ], stream: false)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 12
        request.httpBody = try? JSONEncoder().encode(body)
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(SchemaBuilderChatResponse.self, from: data)
            let result = (decoded.choices?.first?.message?.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return result.isEmpty ? fallback : result
        } catch { return fallback }
    }
    static func local(_ text: String, name: String, type: String) -> String {
        let base = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let subject = name.isEmpty ? "该字段" : "字段 \(name)"
        if base.isEmpty { return "\(subject)（\(type)），用于表示对应业务数据。" }
        if base.hasSuffix("。") || base.hasSuffix(".") { return base }
        return "\(base)，用于描述\(subject)的具体含义。"
    }
}

enum SchemaBuilderClipboard {
    static func copy(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
    }
}

@MainActor
final class SchemaBuilderStore: ObservableObject {
    @Published var fields: [SchemaBuilderField] = SchemaBuilderStore.sample
    @Published var schemaText = ""
    @Published var promptText = ""
    @Published var importText = ""
    @Published var validationText = ""
    @Published var issues: [SchemaBuilderIssue] = []
    @Published var polishingID: UUID?
    @Published var status = ""
    static let sample: [SchemaBuilderField] = [
        SchemaBuilderField(name: "title", type: .string, isRequired: true, desc: "条目标题"),
        SchemaBuilderField(name: "score", type: .number, desc: "评分"),
        SchemaBuilderField(name: "published", type: .boolean, isRequired: true, desc: "是否已发布", defaultValue: "false"),
        SchemaBuilderField(name: "tags", type: .array, desc: "标签列表"),
        SchemaBuilderField(name: "author", type: .object, desc: "作者", children: [
            SchemaBuilderField(name: "name", type: .string, isRequired: true, desc: "作者名"),
            SchemaBuilderField(name: "age", type: .integer, desc: "年龄")
        ])
    ]
    init() { regenerate() }
    var exportData: Data { schemaText.data(using: .utf8) ?? Data() }
    func regenerate() { schemaText = SchemaBuilderGenerator.pretty(SchemaBuilderGenerator.schema(fields)); promptText = SchemaBuilderGenerator.prompt(fields) }
    func update(_ id: UUID, mutate: (inout SchemaBuilderField) -> Void) {
        guard let i = fields.firstIndex(where: { $0.id == id }) else { return }
        mutate(&fields[i]); regenerate()
    }
    func updateChild(_ parent: UUID, _ child: UUID, mutate: (inout SchemaBuilderField) -> Void) {
        guard let i = fields.firstIndex(where: { $0.id == parent }), let j = fields[i].children.firstIndex(where: { $0.id == child }) else { return }
        mutate(&fields[i].children[j]); regenerate()
    }
    func addField() { fields.append(SchemaBuilderField(name: "field_\(fields.count + 1)")); regenerate() }
    func remove(_ id: UUID) { fields.removeAll { $0.id == id }; regenerate() }
    func move(from a: UUID, to b: UUID) {
        guard let i = fields.firstIndex(where: { $0.id == a }), let j = fields.firstIndex(where: { $0.id == b }), i != j else { return }
        fields.insert(fields.remove(at: i), at: j); regenerate()
    }
    func addEnum(_ id: UUID, value: String) { let v = value.trimmingCharacters(in: .whitespacesAndNewlines); guard !v.isEmpty else { return }; update(id) { $0.enumValues.append(v) } }
    func removeEnum(_ id: UUID, at i: Int) { update(id) { if $0.enumValues.indices.contains(i) { $0.enumValues.remove(at: i) } } }
    func addChild(_ parent: UUID) { update(parent) { f in let n = "sub_\(f.children.count + 1)"; f.children.append(SchemaBuilderField(name: n)) } }
    func removeChild(_ parent: UUID, _ child: UUID) { update(parent) { $0.children.removeAll { $0.id == child } } }
    func importSchema() {
        do {
            let parsed = try SchemaBuilderImporter.parse(importText)
            guard !parsed.isEmpty else { status = "未解析到字段"; return }
            fields = parsed; status = "已导入 \(parsed.count) 个字段"; regenerate()
        } catch { status = "导入失败：\(error.localizedDescription)" }
    }
    func runValidation() { issues = SchemaBuilderValidator.validate(validationText, fields: fields); status = issues.isEmpty ? "校验通过，未发现问题" : "发现 \(issues.count) 个问题" }
    func fillSample() { validationText = SchemaBuilderGenerator.sample(fields); runValidation() }
    func polish(_ id: UUID) async {
        guard let i = fields.firstIndex(where: { $0.id == id }) else { return }
        let name = fields[i].name, type = fields[i].type.rawValue, original = fields[i].desc
        polishingID = id; status = "正在润色 \(name)…"
        let result = await SchemaBuilderAIService.polish(original, name: name, type: type)
        polishingID = nil
        if let j = fields.firstIndex(where: { $0.id == id }) { fields[j].desc = result }
        status = "描述已更新（失败时已本地降级）"; regenerate()
    }
}
