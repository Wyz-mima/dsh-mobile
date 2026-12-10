//
//  JSONWorkbenchCore.swift
//  DSHMobile
//
//  JSON 工作台 · 逻辑层
//  负责：JSON 美化 / 压缩 / 校验（含错误行列定位）、
//        JSON → Swift 结构体模型代码生成、keypath 路径查询、
//        树形结构构建、示例库、历史记录（UserDefaults + Codable）。
//  所有自定义类型均以 JSONWorkbench 为前缀，避免与
//  DeveloperToolboxCore / API 契约测试台等既有模块冲突。
//

import Foundation

// MARK: - 处理模式

enum JSONWorkbenchMode: String, Codable, CaseIterable, Identifiable {
    case beautify
    case compress
    case validate
    case swiftModel
    case keypath
    case tree

    var id: String { rawValue }

    var title: String {
        switch self {
        case .beautify:   return "美化"
        case .compress:   return "压缩"
        case .validate:   return "校验"
        case .swiftModel: return "转模型"
        case .keypath:    return "路径查询"
        case .tree:       return "树形浏览"
        }
    }

    var symbol: String {
        switch self {
        case .beautify:   return "wand.and.stars"
        case .compress:   return "arrow.down.right.and.arrow.up.left"
        case .validate:   return "checkmark.seal"
        case .swiftModel: return "chevron.left.forwardslash.chevron.right"
        case .keypath:    return "magnifyingglass"
        case .tree:       return "list.bullet"
        }
    }
}

// MARK: - 数据模型

/// 历史记录条目
struct JSONWorkbenchHistoryItem: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var inputJSON: String
    var modeRaw: String
    var createdAt: Date
    var characterCount: Int
}

/// 示例库条目
struct JSONWorkbenchExample: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var category: String
    var json: String
}

/// 树形浏览节点
struct JSONWorkbenchTreeNode: Identifiable, Hashable {
    var id: UUID = UUID()
    var key: String
    var typeLabel: String
    var valuePreview: String
    var children: [JSONWorkbenchTreeNode]
    var depth: Int
}

/// 路径查询结果
struct JSONWorkbenchKeypathResult: Identifiable, Hashable {
    var id: UUID = UUID()
    var path: String
    var value: String
    var typeLabel: String
}

/// keypath 片段解析结果（内部使用）
private enum JSONWorkbenchPathSegment {
    case key(String)
    case index(String)
}

/// 需要持久化的轻量设置
private struct JSONWorkbenchSettings: Codable {
    var inputText: String = ""
    var selectedModeRaw: String = JSONWorkbenchMode.beautify.rawValue
    var keypathQuery: String = ""
    var rootTypeName: String = "RootModel"
}

// MARK: - Core

final class JSONWorkbenchCore: ObservableObject {

    static let shared = JSONWorkbenchCore()

    // MARK: Published 状态
    @Published var inputText: String = ""
    @Published var outputText: String = ""
    @Published var generatedSwift: String = ""
    @Published var validationMessage: String = ""
    @Published var isValid: Bool = false
    @Published var errorMessage: String?
    @Published var selectedMode: JSONWorkbenchMode = .beautify
    @Published var keypathQuery: String = ""
    @Published var keypathResults: [JSONWorkbenchKeypathResult] = []
    @Published var treeNodes: [JSONWorkbenchTreeNode] = []
    @Published var rootTypeName: String = "RootModel"
    @Published var history: [JSONWorkbenchHistoryItem] = []
    @Published var examples: [JSONWorkbenchExample] = []

    // MARK: UserDefaults 键
    private let historyKey = "JSONWorkbench_history_v1"
    private let settingsKey = "JSONWorkbench_settings_v1"

    private init() {
        loadSettings()
        loadHistory()
        loadExamples()
    }

    /// 当前模式可分享的文本
    var shareableText: String {
        selectedMode == .swiftModel ? generatedSwift : outputText
    }

    // MARK: - 模式分发

    func run() {
        switch selectedMode {
        case .beautify:   beautify()
        case .compress:   compress()
        case .validate:   validate()
        case .swiftModel: generateSwiftModel()
        case .keypath:    queryKeypath()
        case .tree:       buildTree()
        }
    }

    // MARK: - 美化 / 压缩 / 校验

    func beautify() {
        guard let obj = jsonWorkbenchParseInput() else { return }
        outputText = jsonWorkbenchPrettyString(from: obj) ?? ""
        generatedSwift = ""
        isValid = true
        validationMessage = "已美化 · \(outputText.count) 字符"
    }

    func compress() {
        guard let obj = jsonWorkbenchParseInput() else { return }
        let options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: options),
              let text = String(data: data, encoding: .utf8) else {
            errorMessage = "压缩失败"
            return
        }
        outputText = text
        generatedSwift = ""
        isValid = true
        validationMessage = "已压缩 · \(text.count) 字符"
    }

    func validate() {
        guard let obj = jsonWorkbenchParseInput() else { return }
        isValid = true
        errorMessage = nil
        var detail = ""
        if let count = (obj as? [String: Any])?.count {
            detail = " · \(count) 个字段"
        } else if let count = (obj as? [Any])?.count {
            detail = " · \(count) 个元素"
        }
        validationMessage = "✓ 合法 JSON\(detail)"
        outputText = jsonWorkbenchPrettyString(from: obj) ?? ""
    }

    /// 解析输入；失败时给出带行列号的诊断
    private func jsonWorkbenchParseInput() -> Any? {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            isValid = false
            errorMessage = "请先输入 JSON 内容"
            validationMessage = "输入为空"
            return nil
        }
        guard let data = trimmed.data(using: .utf8) else {
            isValid = false
            errorMessage = "文本无法编码为 UTF-8"
            return nil
        }
        do {
            let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            errorMessage = nil
            return obj
        } catch {
            jsonWorkbenchReportValidationError(error, text: trimmed)
            return nil
        }
    }

    private func jsonWorkbenchReportValidationError(_ error: Error, text: String) {
        isValid = false
        let nsError = error as NSError
        var location: Int? = nsError.userInfo["NSJSONSerializationErrorIndex"] as? Int
        if location == nil, let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
            location = underlying.userInfo["NSJSONSerializationErrorIndex"] as? Int
        }
        let position = jsonWorkbenchLineColumn(in: text, at: location)
        let message = "第 \(position.line) 行 第 \(position.column) 列：\(nsError.localizedDescription)"
        errorMessage = message
        validationMessage = message
        outputText = ""
    }

    /// 把字符偏移换算成 1-based 行列
    private func jsonWorkbenchLineColumn(in text: String, at location: Int?) -> (line: Int, column: Int) {
        guard let raw = location, raw >= 0 else { return (1, 1) }
        let ns = text as NSString
        let offset = min(raw, ns.length)
        var line = 1
        var column = offset + 1
        var i = 0
        while i < offset {
            if ns.character(at: i) == 10 {
                line += 1
                column = offset - i
            }
            i += 1
        }
        return (line, column)
    }

    private func jsonWorkbenchPrettyString(from object: Any) -> String? {
        let options: JSONSerialization.WritingOptions = [
            .prettyPrinted, .sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: options) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - JSON → Swift 模型代码生成

    func generateSwiftModel() {
        guard let object = jsonWorkbenchParseInput() else { return }
        let rootName = jsonWorkbenchSanitizeTypeName(rootTypeName)
        var nested: [String] = []
        var body: [String] = []

        if let dict = object as? [String: Any] {
            body.append(jsonWorkbenchBuildStruct(name: rootName, dict: dict, nested: &nested))
        } else if let array = object as? [Any] {
            let elementName = rootName + "Item"
            if let first = array.first, let firstDict = first as? [String: Any] {
                body.append(jsonWorkbenchBuildStruct(name: elementName, dict: firstDict, nested: &nested))
                body.append("typealias \(rootName) = [\(elementName)]")
            } else {
                let elementType = jsonWorkbenchSwiftType(for: array.first ?? NSNull(),
                                                         propertyName: "item",
                                                         nested: &nested)
                body.append("typealias \(rootName) = [\(elementType)]")
            }
        } else {
            errorMessage = "根节点需要是对象或数组"
            validationMessage = "无法生成模型"
            return
        }

        body.append(contentsOf: nested)
        let header = "// 由 JSON 工作台生成 · \(rootName)\n// 简易推断，请按实际业务调整类型与可选性\n\n"
        generatedSwift = header + body.joined(separator: "\n\n") + "\n"
        outputText = generatedSwift
        isValid = true
        validationMessage = "已生成 \(body.count) 个类型"
        errorMessage = nil
    }

    private func jsonWorkbenchBuildStruct(name: String,
                                          dict: [String: Any],
                                          nested: inout [String]) -> String {
        var lines: [String] = ["struct \(name): Codable {"]
        for key in dict.keys.sorted() {
            let property = jsonWorkbenchPropertyName(from: key)
            let type = jsonWorkbenchSwiftType(for: dict[key] ?? NSNull(),
                                              propertyName: key,
                                              nested: &nested)
            lines.append("    let \(property): \(type)")
        }
        lines.append("}")
        return lines.joined(separator: "\n")
    }

    /// 依据 JSON 值递归推断 Swift 类型，并把遇到的子结构体收集到 nested
    private func jsonWorkbenchSwiftType(for value: Any,
                                        propertyName: String,
                                        nested: inout [String]) -> String {
        if value is NSNull { return "Any?" }
        if let dict = value as? [String: Any] {
            let typeName = jsonWorkbenchSanitizeTypeName(propertyName)
            let definition = jsonWorkbenchBuildStruct(name: typeName, dict: dict, nested: &nested)
            nested.append(definition)
            return typeName
        }
        if let array = value as? [Any] {
            guard let first = array.first else { return "[Any]" }
            if let objectDict = first as? [String: Any] {
                let elementName = jsonWorkbenchSanitizeTypeName(propertyName) + "Item"
                let definition = jsonWorkbenchBuildStruct(name: elementName, dict: objectDict, nested: &nested)
                nested.append(definition)
                return "[\(elementName)]"
            }
            let inner = jsonWorkbenchSwiftType(for: first, propertyName: propertyName, nested: &nested)
            return "[\(inner)]"
        }
        if let number = value as? NSNumber {
            return jsonWorkbenchSwiftTypeForNumber(number)
        }
        if value is String { return "String" }
        return "Any"
    }

    /// 用 objCType 区分 Bool / Int / Double，避免 NSNumber 一律被当成 Bool
    private func jsonWorkbenchSwiftTypeForNumber(_ number: NSNumber) -> String {
        let code = String(cString: number.objCType)
        switch code {
        case "c", "B":                       return "Bool"
        case "i", "s", "l", "q", "I", "S", "L", "Q": return "Int"
        case "f", "d":                       return "Double"
        default:                             return "Double"
        }
    }

    private func jsonWorkbenchSanitizeTypeName(_ raw: String) -> String {
        let parts = raw.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        var name = parts.map { String($0.prefix(1)).uppercased() + String($0.dropFirst()) }.joined()
        if name.isEmpty { name = "JSONWorkbenchModel" }
        if let first = name.first, first.isNumber { name = "Model" + name }
        return name
    }

    private func jsonWorkbenchPropertyName(_ raw: String) -> String {
        var name = raw.isEmpty ? "value" : raw
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        name = String(name.map { character -> Character in
            guard let scalar = character.unicodeScalars.first, allowed.contains(scalar) else { return "_" }
            return character
        })
        if let first = name.first, first.isNumber { name = "_" + name }
        let reserved: Set<String> = [
            "class", "struct", "enum", "protocol", "extension", "func", "var", "let",
            "if", "else", "switch", "case", "default", "for", "in", "while", "return",
            "break", "continue", "self", "Self", "super", "init", "deinit", "import",
            "typealias", "where", "guard", "do", "try", "catch", "throw", "as", "is",
            "nil", "true", "false", "associatedtype", "subscript", "operator", "inout",
            "some", "any"
        ]
        if reserved.contains(name) { name = name + "_" }
        return name
    }

    // MARK: - 路径查询

    func queryKeypath() {
        guard let object = jsonWorkbenchParseInput() else { return }
        let segments = jsonWorkbenchSegments(from: keypathQuery)
        guard !segments.isEmpty else {
            keypathResults = []
            outputText = ""
            validationMessage = "请输入查询路径"
            errorMessage = "例如 user.name 或 orders[0].amount"
            return
        }
        keypathResults = jsonWorkbenchResolve(segments, in: object, path: "")
        validationMessage = keypathResults.isEmpty ? "未匹配到路径" : "匹配 \(keypathResults.count) 项"
        errorMessage = nil
        outputText = keypathResults.map { "\($0.path) = \($0.value)" }.joined(separator: "\n")
    }

    private func jsonWorkbenchSegments(from path: String) -> [JSONWorkbenchPathSegment] {
        let characters = Array(path.trimmingCharacters(in: .whitespacesAndNewlines))
        var segments: [JSONWorkbenchPathSegment] = []
        var key = ""
        var i = 0
        while i < characters.count {
            let character = characters[i]
            if character == "." {
                if !key.isEmpty { segments.append(.key(key)); key = "" }
                i += 1
            } else if character == "[" {
                if !key.isEmpty { segments.append(.key(key)); key = "" }
                var j = i + 1
                var indexText = ""
                while j < characters.count && characters[j] != "]" {
                    indexText.append(characters[j])
                    j += 1
                }
                segments.append(.index(indexText))
                i = j + 1
            } else {
                key.append(character)
                i += 1
            }
        }
        if !key.isEmpty { segments.append(.key(key)) }
        return segments
    }

    private func jsonWorkbenchResolve(_ segments: [JSONWorkbenchPathSegment],
                                      in value: Any,
                                      path: String) -> [JSONWorkbenchKeypathResult] {
        guard let first = segments.first else {
            return [JSONWorkbenchKeypathResult(path: path.isEmpty ? "$" : path,
                                               value: jsonWorkbenchDescribe(value),
                                               typeLabel: jsonWorkbenchTypeLabel(of: value))]
        }
        let rest = Array(segments.dropFirst())
        switch first {
        case .key(let key):
            if key == "*" {
                var results: [JSONWorkbenchKeypathResult] = []
                if let dict = value as? [String: Any] {
                    for childKey in dict.keys.sorted() {
                        guard let child = dict[childKey] else { continue }
                        let nextPath = path.isEmpty ? childKey : path + "." + childKey
                        results += jsonWorkbenchResolve(rest, in: child, path: nextPath)
                    }
                } else if let array = value as? [Any] {
                    for (index, element) in array.enumerated() {
                        results += jsonWorkbenchResolve(rest, in: element, path: path + "[\(index)]")
                    }
                }
                return results
            }
            if let dict = value as? [String: Any], let child = dict[key] {
                let nextPath = path.isEmpty ? key : path + "." + key
                return jsonWorkbenchResolve(rest, in: child, path: nextPath)
            }
            return []
        case .index(let rawIndex):
            guard let index = Int(rawIndex),
                  let array = value as? [Any],
                  index >= 0, index < array.count else { return [] }
            return jsonWorkbenchResolve(rest, in: array[index], path: path + "[\(index)]")
        }
    }

    // MARK: - 树形浏览

    func buildTree() {
        guard let object = jsonWorkbenchParseInput() else { return }
        treeNodes = [jsonWorkbenchTreeNode(for: object, key: "$", depth: 0)]
        validationMessage = "已构建 \(treeNodes.count) 棵根节点"
        errorMessage = nil
    }

    private func jsonWorkbenchTreeNode(for value: Any, key: String, depth: Int) -> JSONWorkbenchTreeNode {
        var children: [JSONWorkbenchTreeNode] = []
        if let dict = value as? [String: Any] {
            children = dict.keys.sorted().map { childKey in
                jsonWorkbenchTreeNode(for: dict[childKey] ?? NSNull(), key: childKey, depth: depth + 1)
            }
        } else if let array = value as? [Any] {
            children = array.enumerated().map { offset, element in
                jsonWorkbenchTreeNode(for: element, key: "[\(offset)]", depth: depth + 1)
            }
        }
        return JSONWorkbenchTreeNode(key: key,
                                     typeLabel: jsonWorkbenchTypeLabel(of: value),
                                     valuePreview: jsonWorkbenchDescribe(value),
                                     children: children,
                                     depth: depth)
    }

    private func jsonWorkbenchTypeLabel(of value: Any) -> String {
        if value is NSNull { return "null" }
        if let dict = value as? [String: Any] { return "Object·\(dict.count)" }
        if let array = value as? [Any] { return "Array·\(array.count)" }
        if let number = value as? NSNumber { return jsonWorkbenchSwiftTypeForNumber(number) }
        if value is String { return "String" }
        return "Any"
    }

    private func jsonWorkbenchDescribe(_ value: Any) -> String {
        if value is NSNull { return "null" }
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        let options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]
        if let dict = value as? [String: Any],
           let data = try? JSONSerialization.data(withJSONObject: dict, options: options),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        if let array = value as? [Any],
           let data = try? JSONSerialization.data(withJSONObject: array, options: options),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return "\(value)"
    }

    // MARK: - 示例库

    private func loadExamples() {
        examples = [
            JSONWorkbenchExample(name: "用户档案", category: "对象", json: """
{
  "id": 1001,
  "name": "林晓",
  "isVip": true,
  "score": 92.5,
  "profile": {
    "city": "深圳",
    "level": 3
  },
  "tags": ["Swift", "iOS"]
}
"""),
            JSONWorkbenchExample(name: "订单列表", category: "数组", json: """
{
  "orders": [
    { "orderId": "A001", "amount": 128, "paid": true },
    { "orderId": "A002", "amount": 59.9, "paid": false }
  ],
  "total": 2
}
"""),
            JSONWorkbenchExample(name: "接口响应", category: "嵌套", json: """
{
  "code": 0,
  "message": "ok",
  "data": {
    "user": { "id": 7, "nickname": "Alex" },
    "tokens": { "access": "abc", "refresh": "def" }
  }
}
"""),
            JSONWorkbenchExample(name: "配置项", category: "扁平", json: """
{
  "theme": "dark",
  "fontSize": 15,
  "autoSync": true,
  "retryCount": 3,
  "endpoint": "https://example.com/api"
}
"""),
            JSONWorkbenchExample(name: "数字矩阵", category: "数组", json: """
{
  "matrix": [[1, 2, 3], [4, 5, 6]],
  "flattened": [1, 2, 3, 4, 5, 6]
}
"""),
            JSONWorkbenchExample(name: "空与混合", category: "边界", json: """
{
  "nothing": null,
  "list": [],
  "object": {},
  "flag": false,
  "ratio": 0.75
}
""")
        ]
    }

    func loadExample(_ example: JSONWorkbenchExample) {
        inputText = example.json
        persistSettings()
        run()
    }

    // MARK: - 历史记录

    func saveToHistory() {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let firstLine = trimmed.components(separatedBy: .newlines).first ?? trimmed
        let title = String(firstLine.prefix(24))
        let item = JSONWorkbenchHistoryItem(title: title.isEmpty ? "未命名" : title,
                                            inputJSON: inputText,
                                            modeRaw: selectedMode.rawValue,
                                            createdAt: Date(),
                                            characterCount: inputText.count)
        history.insert(item, at: 0)
        if history.count > 60 { history = Array(history.prefix(60)) }
        persistHistory()
    }

    func deleteHistoryItem(id: UUID) {
        history.removeAll { $0.id == id }
        persistHistory()
    }

    func clearHistory() {
        history.removeAll()
        persistHistory()
    }

    func loadHistoryItem(_ item: JSONWorkbenchHistoryItem) {
        inputText = item.inputJSON
        if let mode = JSONWorkbenchMode(rawValue: item.modeRaw) { selectedMode = mode }
        persistSettings()
        run()
    }

    private func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let items = try? JSONDecoder().decode([JSONWorkbenchHistoryItem].self, from: data) else { return }
        history = items
    }

    private func persistHistory() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        UserDefaults.standard.set(data, forKey: historyKey)
    }

    // MARK: - 设置持久化

    func updateSettings() {
        persistSettings()
    }

    private func loadSettings() {
        guard let data = UserDefaults.standard.data(forKey: settingsKey),
              let settings = try? JSONDecoder().decode(JSONWorkbenchSettings.self, from: data) else { return }
        inputText = settings.inputText
        keypathQuery = settings.keypathQuery
        rootTypeName = settings.rootTypeName
        if let mode = JSONWorkbenchMode(rawValue: settings.selectedModeRaw) { selectedMode = mode }
    }

    private func persistSettings() {
        let settings = JSONWorkbenchSettings(inputText: inputText,
                                             selectedModeRaw: selectedMode.rawValue,
                                             keypathQuery: keypathQuery,
                                             rootTypeName: rootTypeName)
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: settingsKey)
    }

    func clearInput() {
        inputText = ""
        outputText = ""
        generatedSwift = ""
        keypathResults = []
        treeNodes = []
        validationMessage = ""
        isValid = false
        errorMessage = nil
        persistSettings()
    }
}
