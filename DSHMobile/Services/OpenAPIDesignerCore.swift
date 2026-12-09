import Foundation
import SwiftUI

// MARK: - 数据模型

/// API 请求方法。使用字符串原始值，便于直接写入 OpenAPI 文档的键。
enum OpenAPIDesignerMethod: String, Codable, CaseIterable, Identifiable, Equatable, Hashable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"

    var id: String { return rawValue }

    /// 用于列表徽标的系统图标。
    var symbolName: String {
        switch self {
        case .get: return "arrow.down.circle"
        case .post: return "plus.circle"
        case .put: return "arrow.triangle.2.circlepath"
        case .patch: return "wrench"
        case .delete: return "trash.circle"
        }
    }
}

/// 字段类型：同时用于请求参数、响应字段与 OpenAPI schema.type。
enum OpenAPIDesignerFieldType: String, Codable, CaseIterable, Identifiable, Equatable, Hashable {
    case string = "string"
    case integer = "integer"
    case number = "number"
    case boolean = "boolean"
    case array = "array"
    case object = "object"

    var id: String { return rawValue }

    /// 中文显示名。
    var displayName: String {
        switch self {
        case .string: return "字符串"
        case .integer: return "整数"
        case .number: return "数字"
        case .boolean: return "布尔"
        case .array: return "数组"
        case .object: return "对象"
        }
    }
}

/// 请求参数定义。
struct OpenAPIDesignerParameter: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var type: OpenAPIDesignerFieldType
    /// OpenAPI 参数位置：query / path / header。
    var location: String
    var isRequired: Bool
    var desc: String

    init(id: UUID = UUID(),
         name: String = "",
         type: OpenAPIDesignerFieldType = .string,
         location: String = "query",
         isRequired: Bool = false,
         desc: String = "") {
        self.id = id
        self.name = name
        self.type = type
        self.location = location
        self.isRequired = isRequired
        self.desc = desc
    }

    /// 容错解码：外部导入的 JSON 即使缺字段也能读入。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        self.name = (try? container.decode(String.self, forKey: .name)) ?? ""
        self.type = (try? container.decode(OpenAPIDesignerFieldType.self, forKey: .type)) ?? .string
        self.location = (try? container.decode(String.self, forKey: .location)) ?? "query"
        self.isRequired = (try? container.decode(Bool.self, forKey: .isRequired)) ?? false
        self.desc = (try? container.decode(String.self, forKey: .desc)) ?? ""
    }
}

/// 响应字段定义，是示例数据生成器的输入。
struct OpenAPIDesignerField: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var type: OpenAPIDesignerFieldType
    /// 仅当 type 为 array 时有效，表示元素类型。
    var itemType: OpenAPIDesignerFieldType?
    /// 自定义示例值；留空时使用生成器按类型生成。
    var sample: String

    init(id: UUID = UUID(),
         name: String = "",
         type: OpenAPIDesignerFieldType = .string,
         itemType: OpenAPIDesignerFieldType? = nil,
         sample: String = "") {
        self.id = id
        self.name = name
        self.type = type
        self.itemType = itemType
        self.sample = sample
    }

    /// 容错解码。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        self.name = (try? container.decode(String.self, forKey: .name)) ?? ""
        self.type = (try? container.decode(OpenAPIDesignerFieldType.self, forKey: .type)) ?? .string
        self.itemType = try? container.decode(OpenAPIDesignerFieldType.self, forKey: .itemType)
        self.sample = (try? container.decode(String.self, forKey: .sample)) ?? ""
    }
}

/// 一个 API 端点定义。
struct OpenAPIDesignerEndpoint: Identifiable, Codable, Equatable {
    var id: UUID
    var path: String
    var method: OpenAPIDesignerMethod
    var summary: String
    var detail: String
    var parameters: [OpenAPIDesignerParameter]
    var fields: [OpenAPIDesignerField]
    /// 响应示例 JSON（字符串形式），Mock 预览与 OpenAPI example 均取自这里。
    var exampleJSON: String
    /// 标记该示例是否由生成器生成。
    var isGenerated: Bool

    init(id: UUID = UUID(),
         path: String = "/",
         method: OpenAPIDesignerMethod = .get,
         summary: String = "",
         detail: String = "",
         parameters: [OpenAPIDesignerParameter] = [],
         fields: [OpenAPIDesignerField] = [],
         exampleJSON: String = "{}",
         isGenerated: Bool = false) {
        self.id = id
        self.path = path
        self.method = method
        self.summary = summary
        self.detail = detail
        self.parameters = parameters
        self.fields = fields
        self.exampleJSON = exampleJSON
        self.isGenerated = isGenerated
    }

    /// 容错解码。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        self.path = (try? container.decode(String.self, forKey: .path)) ?? "/"
        self.method = (try? container.decode(OpenAPIDesignerMethod.self, forKey: .method)) ?? .get
        self.summary = (try? container.decode(String.self, forKey: .summary)) ?? ""
        self.detail = (try? container.decode(String.self, forKey: .detail)) ?? ""
        self.parameters = (try? container.decode([OpenAPIDesignerParameter].self, forKey: .parameters)) ?? []
        self.fields = (try? container.decode([OpenAPIDesignerField].self, forKey: .fields)) ?? []
        self.exampleJSON = (try? container.decode(String.self, forKey: .exampleJSON)) ?? "{}"
        self.isGenerated = (try? container.decode(Bool.self, forKey: .isGenerated)) ?? false
    }
}

/// 写入 UserDefaults 的完整数据。
struct OpenAPIDesignerStore: Codable {
    var title: String
    var version: String
    var serverURL: String
    var endpoints: [OpenAPIDesignerEndpoint]

    init(title: String = "DSH API",
         version: String = "1.0.0",
         serverURL: String = "https://api.example.com",
         endpoints: [OpenAPIDesignerEndpoint] = []) {
        self.title = title
        self.version = version
        self.serverURL = serverURL
        self.endpoints = endpoints
    }

    /// 容错解码，支持导入缺字段的备份。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.title = (try? container.decode(String.self, forKey: .title)) ?? "DSH API"
        self.version = (try? container.decode(String.self, forKey: .version)) ?? "1.0.0"
        self.serverURL = (try? container.decode(String.self, forKey: .serverURL)) ?? "https://api.example.com"
        self.endpoints = (try? container.decode([OpenAPIDesignerEndpoint].self, forKey: .endpoints)) ?? []
    }
}

// MARK: - 纯函数工具（示例生成 / JSON 处理）

/// 按字段类型为单个字段生成 JSON 兼容的示例值。
/// - Parameter field: 字段定义；若有自定义 sample 则优先使用。
/// - Returns: 可直接交给 JSONSerialization 的 Any 值。
private func oad_sampleValue(for field: OpenAPIDesignerField) -> Any {
    let custom = field.sample.trimmingCharacters(in: .whitespacesAndNewlines)
    let baseName = field.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let name = baseName.isEmpty ? "value" : baseName

    switch field.type {
    case .string:
        return custom.isEmpty ? (name + "_demo") : custom
    case .integer:
        if !custom.isEmpty, let number = Int(custom) { return number }
        return 42
    case .number:
        if !custom.isEmpty, let number = Double(custom) { return number }
        return 3.14
    case .boolean:
        if !custom.isEmpty, let flag = Bool(custom) { return flag }
        return true
    case .array:
        let element = OpenAPIDesignerField(name: name,
                                           type: field.itemType ?? .string,
                                           sample: custom)
        return [oad_sampleValue(for: element)]
    case .object:
        return ["key": "value"]
    }
}

/// 由响应字段列表生成美化后的示例 JSON 字符串。
private func oad_generateExampleJSON(from fields: [OpenAPIDesignerField]) -> String {
    var object: [String: Any] = [:]
    for field in fields {
        let name = field.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { continue }
        object[name] = oad_sampleValue(for: field)
    }
    guard let data = try? JSONSerialization.data(withJSONObject: object,
                                                options: [.prettyPrinted, .sortedKeys]),
          let text = String(data: data, encoding: .utf8) else {
        return "{}"
    }
    return text
}

/// 将任意 JSON 字符串美化；非法 JSON 时原样返回。
private func oad_beautify(_ json: String) -> String {
    guard let data = json.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data, options: []),
          let pretty = try? JSONSerialization.data(withJSONObject: object,
                                                   options: [.prettyPrinted, .sortedKeys]),
          let text = String(data: pretty, encoding: .utf8) else {
        return json
    }
    return text
}

/// 将 JSON 字符串解析为可嵌入的 Any；失败时返回带原文的对象，保证 JSONSerialization 不崩。
private func oad_parseAny(_ json: String) -> Any {
    guard let data = json.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data, options: []) else {
        return ["raw": json]
    }
    return object
}

/// 由方法与路径生成合法的 operationId。
private func oad_operationID(for endpoint: OpenAPIDesignerEndpoint) -> String {
    let raw = endpoint.method.rawValue.lowercased() + "_" + endpoint.path
    var result = ""
    for character in raw {
        if character.isLetter || character.isNumber {
            result.append(character)
        } else {
            result.append("_")
        }
    }
    while result.contains("__") {
        result = result.replacingOccurrences(of: "__", with: "_")
    }
    return result.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
}

// MARK: - 状态管理

/// API Mock / OpenAPI 设计器核心：端点增删改、示例数据生成、Mock 响应、
/// OpenAPI 3.0 导出、本地持久化与 JSON 导入。全部纯本地实现。
class OpenAPIDesignerCore: ObservableObject {
    /// 全部数据（只读对外）。
    @Published private(set) var store: OpenAPIDesignerStore
    /// 当前选中的端点标识。
    @Published var selectedEndpointID: UUID? = nil

    private let storageKey = "OpenAPIDesigner.Store.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(OpenAPIDesignerStore.self, from: data) {
            self.store = decoded
        } else {
            self.store = OpenAPIDesignerCore.makeDefaultStore()
        }
    }

    // MARK: 本地持久化

    /// 将当前数据写入 UserDefaults。
    func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    /// 恢复内置示例端点集。
    func resetToDefaults() {
        store = OpenAPIDesignerCore.makeDefaultStore()
        selectedEndpointID = nil
        save()
    }

    /// 导出备份 JSON（端点集 + 文档信息），可复制到剪贴板。
    func exportBackupJSON() -> String {
        guard let data = try? JSONEncoder().encode(store),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return oad_beautify(text)
    }

    /// 导入端点数组或完整备份 JSON。
    /// - Returns: 成功返回 nil，失败返回中文错误说明。
    @discardableResult
    func importJSON(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "内容为空" }
        guard let data = trimmed.data(using: .utf8) else { return "文本编码失败" }

        let decoder = JSONDecoder()
        if let importedStore = try? decoder.decode(OpenAPIDesignerStore.self, from: data) {
            store = importedStore
            selectedEndpointID = nil
            save()
            return nil
        }
        if let importedEndpoints = try? decoder.decode([OpenAPIDesignerEndpoint].self, from: data) {
            store.endpoints = importedEndpoints
            selectedEndpointID = nil
            save()
            return nil
        }
        return "无法识别的 JSON 结构（支持端点数组或完整备份）"
    }

    // MARK: 文档信息

    /// 更新 OpenAPI info 与 server 信息。
    func updateDocumentInfo(title: String, version: String, serverURL: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        store.title = cleanTitle.isEmpty ? "DSH API" : cleanTitle
        let cleanVersion = version.trimmingCharacters(in: .whitespacesAndNewlines)
        store.version = cleanVersion.isEmpty ? "1.0.0" : cleanVersion
        let cleanURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        store.serverURL = cleanURL.isEmpty ? "https://api.example.com" : cleanURL
        save()
    }

    // MARK: 端点增删改

    /// 规范化路径，保证以 "/" 开头。
    private func normalizedPath(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "/" }
        return trimmed.hasPrefix("/") ? trimmed : "/" + trimmed
    }

    /// 对指定端点执行修改并持久化。
    private func mutateEndpoint(id: UUID, _ change: (inout OpenAPIDesignerEndpoint) -> Void) {
        guard let index = store.endpoints.firstIndex(where: { $0.id == id }) else { return }
        change(&store.endpoints[index])
        save()
    }

    /// 新增端点。
    func addEndpoint(path: String,
                     method: OpenAPIDesignerMethod,
                     summary: String,
                     detail: String) {
        let endpoint = OpenAPIDesignerEndpoint(path: normalizedPath(path),
                                               method: method,
                                               summary: summary.trimmingCharacters(in: .whitespacesAndNewlines),
                                               detail: detail.trimmingCharacters(in: .whitespacesAndNewlines),
                                               exampleJSON: "{}",
                                               isGenerated: false)
        store.endpoints.append(endpoint)
        selectedEndpointID = endpoint.id
        save()
    }

    /// 编辑端点基本信息。
    func updateEndpoint(id: UUID,
                        path: String,
                        method: OpenAPIDesignerMethod,
                        summary: String,
                        detail: String) {
        mutateEndpoint(id: id) { endpoint in
            endpoint.path = normalizedPath(path)
            endpoint.method = method
            endpoint.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
            endpoint.detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// 删除端点。
    func deleteEndpoint(id: UUID) {
        store.endpoints.removeAll { $0.id == id }
        if selectedEndpointID == id { selectedEndpointID = nil }
        save()
    }

    /// 复制端点（新标识），便于快速改造成新接口。
    func duplicateEndpoint(id: UUID) {
        guard let source = store.endpoints.first(where: { $0.id == id }) else { return }
        var copy = source
        copy.id = UUID()
        copy.summary = source.summary.isEmpty ? "副本" : (source.summary + "（副本）")
        store.endpoints.append(copy)
        selectedEndpointID = copy.id
        save()
    }

    // MARK: 请求参数

    /// 为端点添加请求参数。
    func addParameter(to endpointID: UUID,
                      name: String,
                      type: OpenAPIDesignerFieldType,
                      location: String,
                      isRequired: Bool,
                      desc: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        let cleanLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
        let parameter = OpenAPIDesignerParameter(name: cleanName,
                                                 type: type,
                                                 location: cleanLocation.isEmpty ? "query" : cleanLocation,
                                                 isRequired: isRequired,
                                                 desc: desc.trimmingCharacters(in: .whitespacesAndNewlines))
        mutateEndpoint(id: endpointID) { $0.parameters.append(parameter) }
    }

    /// 删除端点的指定请求参数。
    func deleteParameter(endpointID: UUID, parameterID: UUID) {
        mutateEndpoint(id: endpointID) { $0.parameters.removeAll { $0.id == parameterID } }
    }

    // MARK: 响应字段与示例生成

    /// 为端点添加响应字段。
    func addField(to endpointID: UUID,
                  name: String,
                  type: OpenAPIDesignerFieldType,
                  itemType: OpenAPIDesignerFieldType,
                  sample: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        let field = OpenAPIDesignerField(name: cleanName,
                                         type: type,
                                         itemType: type == .array ? itemType : nil,
                                         sample: sample.trimmingCharacters(in: .whitespacesAndNewlines))
        mutateEndpoint(id: endpointID) { $0.fields.append(field) }
    }

    /// 删除端点的指定响应字段。
    func deleteField(endpointID: UUID, fieldID: UUID) {
        mutateEndpoint(id: endpointID) { $0.fields.removeAll { $0.id == fieldID } }
    }

    /// 根据响应字段重新生成示例 JSON。
    func regenerateExample(for endpointID: UUID) {
        mutateEndpoint(id: endpointID) { endpoint in
            endpoint.exampleJSON = oad_generateExampleJSON(from: endpoint.fields)
            endpoint.isGenerated = true
        }
    }

    /// 直接设置示例 JSON（用于手动编辑场景）。
    func setExampleJSON(_ json: String, for endpointID: UUID) {
        mutateEndpoint(id: endpointID) { endpoint in
            endpoint.exampleJSON = json
            endpoint.isGenerated = false
        }
    }

    /// 本地 Mock 调用：直接返回美化后的示例响应，不发起任何网络请求。
    func mockResponse(for endpointID: UUID) -> String {
        guard let endpoint = store.endpoints.first(where: { $0.id == endpointID }) else { return "{}" }
        return oad_beautify(endpoint.exampleJSON)
    }

    /// 对外暴露的 JSON 美化工具。
    func beautifiedJSON(_ text: String) -> String {
        return oad_beautify(text)
    }

    // MARK: OpenAPI 导出

    /// 将当前端点集序列化为 OpenAPI 3.0 JSON 文档。
    func openAPIJSON() -> String {
        var paths: [String: [String: Any]] = [:]

        for endpoint in store.endpoints {
            let path = endpoint.path.isEmpty ? "/" : endpoint.path
            var pathItem = paths[path] ?? [String: Any]()
            var operation: [String: Any] = [:]

            operation["summary"] = endpoint.summary
            operation["description"] = endpoint.detail
            operation["operationId"] = oad_operationID(for: endpoint)

            var parameters: [[String: Any]] = []
            for parameter in endpoint.parameters {
                let name = parameter.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                var item: [String: Any] = [:]
                item["name"] = name
                item["in"] = parameter.location.isEmpty ? "query" : parameter.location
                item["required"] = parameter.isRequired
                item["description"] = parameter.desc
                item["schema"] = ["type": parameter.type.rawValue]
                parameters.append(item)
            }
            if !parameters.isEmpty {
                operation["parameters"] = parameters
            }

            let media: [String: Any] = [
                "schema": ["type": "object"],
                "example": oad_parseAny(endpoint.exampleJSON)
            ]
            let okResponse: [String: Any] = [
                "description": "成功响应",
                "content": ["application/json": media]
            ]
            operation["responses"] = ["200": okResponse]

            pathItem[endpoint.method.rawValue] = operation
            paths[path] = pathItem
        }

        let document: [String: Any] = [
            "openapi": "3.0.3",
            "info": [
                "title": store.title,
                "version": store.version,
                "description": "由 OpenAPIDesigner 生成的本地 API 设计草稿"
            ],
            "servers": [["url": store.serverURL]],
            "paths": paths
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: document,
                                                    options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    // MARK: 内置示例

    /// 构造内置的三个示例端点：用户列表、创建用户、健康检查。
    static func makeDefaultStore() -> OpenAPIDesignerStore {
        let listFields = [
            OpenAPIDesignerField(name: "id", type: .integer),
            OpenAPIDesignerField(name: "name", type: .string),
            OpenAPIDesignerField(name: "active", type: .boolean),
            OpenAPIDesignerField(name: "tags", type: .array, itemType: .string)
        ]
        let listEndpoint = OpenAPIDesignerEndpoint(
            path: "/users",
            method: .get,
            summary: "获取用户列表",
            detail: "按页码分页返回用户基础信息。",
            parameters: [
                OpenAPIDesignerParameter(name: "page", type: .integer, location: "query", isRequired: false, desc: "页码，从 1 开始"),
                OpenAPIDesignerParameter(name: "keyword", type: .string, location: "query", isRequired: false, desc: "按名称模糊搜索")
            ],
            fields: listFields,
            exampleJSON: oad_generateExampleJSON(from: listFields),
            isGenerated: true
        )

        let createFields = [
            OpenAPIDesignerField(name: "id", type: .integer),
            OpenAPIDesignerField(name: "name", type: .string),
            OpenAPIDesignerField(name: "email", type: .string),
            OpenAPIDesignerField(name: "vip", type: .boolean, sample: "false")
        ]
        let createEndpoint = OpenAPIDesignerEndpoint(
            path: "/users",
            method: .post,
            summary: "创建用户",
            detail: "根据请求体创建一个新用户并返回完整对象。",
            parameters: [
                OpenAPIDesignerParameter(name: "name", type: .string, location: "query", isRequired: true, desc: "用户名称"),
                OpenAPIDesignerParameter(name: "email", type: .string, location: "query", isRequired: true, desc: "邮箱地址")
            ],
            fields: createFields,
            exampleJSON: oad_generateExampleJSON(from: createFields),
            isGenerated: true
        )

        let healthFields = [
            OpenAPIDesignerField(name: "status", type: .string, sample: "ok"),
            OpenAPIDesignerField(name: "uptime", type: .integer, sample: "86400"),
            OpenAPIDesignerField(name: "healthy", type: .boolean, sample: "true")
        ]
        let healthEndpoint = OpenAPIDesignerEndpoint(
            path: "/health",
            method: .get,
            summary: "健康检查",
            detail: "返回服务运行状态，用于探活。",
            parameters: [],
            fields: healthFields,
            exampleJSON: oad_generateExampleJSON(from: healthFields),
            isGenerated: true
        )

        return OpenAPIDesignerStore(endpoints: [listEndpoint, createEndpoint, healthEndpoint])
    }
}
