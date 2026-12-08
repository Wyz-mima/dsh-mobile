//
//  ToolPipelineCore.swift
//  DSHMobile · 多工具链式编排（纯 Swift 核心层）
//
//  自包含：仅依赖 Foundation。Swift 5.9 / iOS 17+，不使用任何 iOS 26 API，
//  因此无需 #if compiler(>=6.2) / #available 双保护，旧 SDK（iPhoneOS18.5）可直接编译。
//
//  这一层不引用任何工程内类型（ChatViewModel / NativeToolsService / MCPClient 等），
//  只通过注入的 Executor 闭包调用「已有工具体系」：
//      typealias Executor = (String, [String: Any]) async -> [String: Any]
//  与 NativeToolsService.execute / MCPServerStore.call / PluginStore 的返回结构一致。
//
//  职责：
//  1. 数据模型（ToolPipeline / PipelineStep / PipelineValue）—— Codable，可持久化、可单元测试。
//  2. PipelineContext —— 把上一步的返回按路径取出，注入下一步的参数（值传递，无副作用）。
//  3. PipelineEngine —— 顺序执行状态机，产出逐步时间线 PipelineRun。
//  4. PipelineParser —— 把大模型输出的 JSON（含 ```json 围栏）容错解析成流水线。
//  5. PipelineSchema —— 生成 function calling 定义，让模型能产出可直接解析的流水线 JSON。
//
//  注意：全部构造参数按声明顺序传递；不用 NSString.replacementString(for:in:offset:template:)。
//

import Foundation

// MARK: - 错误策略

enum PipelineErrorPolicy: String, Codable, CaseIterable, Identifiable, Sendable {
    case stop            // 任一步失败即中止
    case continueOnError // 记录失败但继续跑完（默认展示为「跳过失败步骤」）

    var id: String { rawValue }

    var label: String {
        switch self {
        case .stop: return "失败即停止"
        case .continueOnError: return "跳过失败步骤"
        }
    }
}

// MARK: - 运行状态

enum PipelineStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case running
    case completed
    case partial    // 全部步骤都执行了，但有失败
    case failed     // 中途因失败中止
    case cancelled

    var id: String { rawValue }

    var label: String {
        switch self {
        case .running:   return "执行中"
        case .completed: return "全部成功"
        case .partial:   return "部分成功"
        case .failed:    return "已中止"
        case .cancelled: return "已取消"
        }
    }

    var symbol: String {
        switch self {
        case .running:   return "ellipsis.circle.fill"
        case .completed: return "checkmark.circle.fill"
        case .partial:   return "exclamationmark.triangle.fill"
        case .failed:    return "xmark.circle.fill"
        case .cancelled: return "stop.circle.fill"
        }
    }
}

// MARK: - 参数值模板

/// 一个参数值可以是字面量、引用上一步输出、或引用流水线输入。
/// 引用时用 path 逐层取键；数组下标写成十进制字符串（例如 "0"）。
struct PipelineValue: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case literal
        case fromStep
        case fromInput
    }

    var kind: Kind
    var text: String
    var path: [String]
    var fallback: String

    init(kind: Kind, text: String, path: [String], fallback: String) {
        self.kind = kind
        self.text = text
        self.path = path
        self.fallback = fallback
    }

    enum CodingKeys: String, CodingKey {
        case kind, text, path, fallback
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decode(Kind.self, forKey: .kind)) ?? .literal
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        path = (try? c.decode([String].self, forKey: .path)) ?? []
        fallback = (try? c.decode(String.self, forKey: .fallback)) ?? ""
    }

    // 工厂方法：调用时一律按声明顺序传参。

    static func literal(_ text: String) -> PipelineValue {
        PipelineValue(kind: .literal, text: text, path: [], fallback: "")
    }

    static func fromStep(_ alias: String, path: [String], fallback: String) -> PipelineValue {
        PipelineValue(kind: .fromStep, text: alias, path: path, fallback: fallback)
    }

    static func fromInput(_ key: String, path: [String], fallback: String) -> PipelineValue {
        PipelineValue(kind: .fromInput, text: key, path: path, fallback: fallback)
    }

    var displayText: String {
        switch kind {
        case .literal:
            return text
        case .fromStep:
            let suffix = path.isEmpty ? "" : " · \(path.joined(separator: "."))"
            return "← 步骤[\(text)]\(suffix)"
        case .fromInput:
            let suffix = path.isEmpty ? "" : " · \(path.joined(separator: "."))"
            return "← 输入[\(text)]\(suffix)"
        }
    }
}

// MARK: - 流水线步骤

struct PipelineStep: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var alias: String      // 下游引用用的短名，必须唯一
    var tool: String       // 已有工具体系中的工具名
    var args: [String: PipelineValue]
    var note: String

    init(id: UUID, alias: String, tool: String, args: [String: PipelineValue], note: String) {
        self.id = id
        self.alias = alias
        self.tool = tool
        self.args = args
        self.note = note
    }

    enum CodingKeys: String, CodingKey {
        case id, alias, tool, args, note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let resolvedID = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        id = resolvedID
        alias = (try? c.decode(String.self, forKey: .alias)) ?? "step_\(resolvedID.uuidString.prefix(6))"
        tool = (try? c.decode(String.self, forKey: .tool)) ?? ""
        args = (try? c.decode([String: PipelineValue].self, forKey: .args)) ?? [:]
        note = (try? c.decode(String.self, forKey: .note)) ?? ""
    }
}

// MARK: - 流水线

struct ToolPipeline: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var summary: String
    var steps: [PipelineStep]
    var onError: PipelineErrorPolicy
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID,
        name: String,
        summary: String,
        steps: [PipelineStep],
        onError: PipelineErrorPolicy,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.steps = steps
        self.onError = onError
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, summary, steps, onError, createdAt, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? "未命名流水线"
        summary = (try? c.decode(String.self, forKey: .summary)) ?? ""
        steps = (try? c.decode([PipelineStep].self, forKey: .steps)) ?? []
        onError = (try? c.decode(PipelineErrorPolicy.self, forKey: .onError)) ?? .stop
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
    }

    /// 引用完整性检查：alias 不得重复、不得为空，工具名不得为空。
    var validationErrors: [String] {
        var problems: [String] = []
        var seen = Set<String>()
        for step in steps {
            let a = step.alias.trimmingCharacters(in: .whitespacesAndNewlines)
            if a.isEmpty { problems.append("有步骤缺少别名") }
            if seen.contains(a) { problems.append("别名「\(a)」重复") }
            seen.insert(a)
            if step.tool.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                problems.append("步骤「\(a)」缺少工具名")
            }
        }
        let known = seen
        for step in steps {
            for value in step.args.values where value.kind == .fromStep {
                if !known.contains(value.text) {
                    problems.append("步骤「\(step.alias)」引用了不存在的别名「\(value.text)」")
                }
            }
        }
        return problems
    }
}

// MARK: - 上下文：取值 / 解析 / 序列化

enum PipelineContext {

    /// 把 Any 按路径取出。字典按键，数组按下标（十进制字符串）。
    static func lookup(_ root: Any, path: [String]) -> Any? {
        var current = root
        for key in path {
            if let dict = current as? [String: Any] {
                guard let next = dict[key] else { return nil }
                current = next
            } else if let array = current as? [Any],
                      let index = Int(key), array.indices.contains(index) {
                current = array[index]
            } else if let array = current as? [String],
                      let index = Int(key), array.indices.contains(index) {
                current = array[index]
            } else {
                return nil
            }
        }
        return current
    }

    /// Any -> 字符串。字符串直出；其它用 JSON 片段编码，便于注入到下游参数。
    static func stringify(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "" }
        if let text = value as? String { return text }
        if let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return String(describing: value)
    }

    /// 字面量字符串尽量还原成结构化 JSON 值（对象/数组/bool/null/数字），否则保持字符串。
    static func coerce(_ text: String) -> Any {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "true" { return true }
        if trimmed == "false" { return false }
        if trimmed == "null" { return NSNull() }
        if let data = trimmed.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data),
           object is [String: Any] || object is [Any] {
            return object
        }
        if let number = NumberFormatter().number(from: trimmed) { return number }
        return text
    }

    /// Any -> 可存储 JSON 字符串；失败时给出可读占位而不是崩溃。
    static func jsonString(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{\"_unserializable\":true}"
        }
        return text
    }

    /// JSON 字符串 -> [String: Any]（供 UI 展示已存的运行记录）。
    static func dictionary(fromJSON text: String) -> [String: Any] {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: Any] else { return [:] }
        return dict
    }
}

// MARK: - 单次运行的记录模型

struct PipelineStepRecord: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var stepID: UUID
    var alias: String
    var tool: String
    var resolvedArgsJSON: String
    var payloadJSON: String
    var ok: Bool
    var elapsedMS: Int
    var startedAt: Date
    var errorText: String

    init(
        id: UUID,
        stepID: UUID,
        alias: String,
        tool: String,
        resolvedArgsJSON: String,
        payloadJSON: String,
        ok: Bool,
        elapsedMS: Int,
        startedAt: Date,
        errorText: String
    ) {
        self.id = id
        self.stepID = stepID
        self.alias = alias
        self.tool = tool
        self.resolvedArgsJSON = resolvedArgsJSON
        self.payloadJSON = payloadJSON
        self.ok = ok
        self.elapsedMS = elapsedMS
        self.startedAt = startedAt
        self.errorText = errorText
    }

    enum CodingKeys: String, CodingKey {
        case id, stepID, alias, tool, resolvedArgsJSON, payloadJSON, ok, elapsedMS, startedAt, errorText
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        stepID = (try? c.decode(UUID.self, forKey: .stepID)) ?? UUID()
        alias = (try? c.decode(String.self, forKey: .alias)) ?? ""
        tool = (try? c.decode(String.self, forKey: .tool)) ?? ""
        resolvedArgsJSON = (try? c.decode(String.self, forKey: .resolvedArgsJSON)) ?? "{}"
        payloadJSON = (try? c.decode(String.self, forKey: .payloadJSON)) ?? "{}"
        ok = (try? c.decode(Bool.self, forKey: .ok)) ?? false
        elapsedMS = (try? c.decode(Int.self, forKey: .elapsedMS)) ?? 0
        startedAt = (try? c.decode(Date.self, forKey: .startedAt)) ?? Date()
        errorText = (try? c.decode(String.self, forKey: .errorText)) ?? ""
    }

    var resolvedArgs: [String: Any] { PipelineContext.dictionary(fromJSON: resolvedArgsJSON) }
    var payload: [String: Any] { PipelineContext.dictionary(fromJSON: payloadJSON) }

    var symbol: String { ok ? "checkmark.circle.fill" : "xmark.circle.fill" }
}

struct PipelineRun: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var pipelineID: UUID
    var pipelineName: String
    var startedAt: Date
    var finishedAt: Date?
    var elapsedMS: Int
    var status: PipelineStatus
    var inputJSON: String
    var records: [PipelineStepRecord]

    init(
        id: UUID,
        pipelineID: UUID,
        pipelineName: String,
        startedAt: Date,
        finishedAt: Date?,
        elapsedMS: Int,
        status: PipelineStatus,
        inputJSON: String,
        records: [PipelineStepRecord]
    ) {
        self.id = id
        self.pipelineID = pipelineID
        self.pipelineName = pipelineName
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.elapsedMS = elapsedMS
        self.status = status
        self.inputJSON = inputJSON
        self.records = records
    }

    enum CodingKeys: String, CodingKey {
        case id, pipelineID, pipelineName, startedAt, finishedAt, elapsedMS, status, inputJSON, records
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        pipelineID = (try? c.decode(UUID.self, forKey: .pipelineID)) ?? UUID()
        pipelineName = (try? c.decode(String.self, forKey: .pipelineName)) ?? ""
        startedAt = (try? c.decode(Date.self, forKey: .startedAt)) ?? Date()
        finishedAt = try? c.decode(Date.self, forKey: .finishedAt)
        elapsedMS = (try? c.decode(Int.self, forKey: .elapsedMS)) ?? 0
        status = (try? c.decode(PipelineStatus.self, forKey: .status)) ?? .failed
        inputJSON = (try? c.decode(String.self, forKey: .inputJSON)) ?? "{}"
        records = (try? c.decode([PipelineStepRecord].self, forKey: .records)) ?? []
    }

    var input: [String: Any] { PipelineContext.dictionary(fromJSON: inputJSON) }

    /// 最后一步的输出，供「把结果回填输入框」使用。
    var finalPayload: [String: Any] { records.last?.payload ?? [:] }
}

// MARK: - 执行引擎（纯逻辑，可脱离 UI 单元测试）

enum PipelineEngine {

    /// 与工程内已有工具系统的统一契约：
    /// NativeToolsService.execute / MCPServerStore.call / 插件派发都返回 [String: Any]。
    typealias Executor = (String, [String: Any]) async -> [String: Any]

    /// 顺序执行 steps；isCancelled 在每步开始前检查（协作式取消）。
    /// onStep 在每步结束后回调，便于 UI 展示实时时间线。
    static func run(
        pipeline: ToolPipeline,
        input: [String: Any],
        executor: Executor,
        isCancelled: (() -> Bool),
        onStep: ((PipelineStepRecord) -> Void)
    ) async -> PipelineRun {
        let startedAt = Date()
        var outputs: [String: [String: Any]] = [:]
        var records: [PipelineStepRecord] = []

        for step in pipeline.steps {
            if isCancelled() { break }

            var resolved: [String: Any] = [:]
            for (key, value) in step.args {
                resolved[key] = resolve(value, input: input, outputs: outputs)
            }

            let stepStart = Date()
            let payload = await executor(step.tool, resolved)
            let elapsed = Int(Date().timeIntervalSince(stepStart) * 1000)
            let ok = isOK(payload)

            let record = PipelineStepRecord(
                id: UUID(),
                stepID: step.id,
                alias: step.alias,
                tool: step.tool,
                resolvedArgsJSON: PipelineContext.jsonString(resolved),
                payloadJSON: PipelineContext.jsonString(payload),
                ok: ok,
                elapsedMS: elapsed,
                startedAt: stepStart,
                errorText: ok ? "" : PipelineContext.stringify(payload["error"])
            )
            records.append(record)
            outputs[step.alias] = payload
            onStep(record)

            if !ok && pipeline.onError == .stop { break }
        }

        let cancelled = isCancelled()
        let failed = records.contains { !$0.ok }
        let ranAll = records.count == pipeline.steps.count
        let status: PipelineStatus
        if cancelled {
            status = .cancelled
        } else if !failed {
            status = .completed
        } else {
            status = ranAll ? .partial : .failed
        }

        return PipelineRun(
            id: UUID(),
            pipelineID: pipeline.id,
            pipelineName: pipeline.name,
            startedAt: startedAt,
            finishedAt: Date(),
            elapsedMS: Int(Date().timeIntervalSince(startedAt) * 1000),
            status: status,
            inputJSON: PipelineContext.jsonString(input),
            records: records
        )
    }

    /// 解析单个参数模板。找不到引用时回退到 fallback，绝不抛错中断整条流水线。
    static func resolve(
        _ value: PipelineValue,
        input: [String: Any],
        outputs: [String: [String: Any]]
    ) -> Any {
        switch value.kind {
        case .literal:
            return PipelineContext.coerce(value.text)
        case .fromStep:
            guard let payload = outputs[value.text],
                  let found = PipelineContext.lookup(payload, path: value.path) else {
                return PipelineContext.coerce(value.fallback)
            }
            return PipelineContext.stringify(found)
        case .fromInput:
            guard let found = PipelineContext.lookup(input, path: [value.text] + value.path) else {
                return PipelineContext.coerce(value.fallback)
            }
            return PipelineContext.stringify(found)
        }
    }

    /// 与 NativeToolResult.payload / MCPServerStore.call 的约定一致：
    /// 有 ok 字段听 ok；无 ok 字段时以是否存在 error 判定。
    static func isOK(_ payload: [String: Any]) -> Bool {
        if let flag = payload["ok"] as? Bool { return flag }
        if let number = payload["ok"] as? NSNumber { return number.boolValue }
        return payload["error"] == nil
    }
}

// MARK: - 容错解析器（模型输出 -> 流水线）

enum PipelineParser {

    /// 从模型文本中解析流水线。支持 ```json 围栏、前后解释文字、字段名别名。
    static func parse(_ text: String, maxSteps: Int = 12) -> ToolPipeline? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let dict = jsonObject(in: clean) else { return nil }

        let name = stringValue(dict["name"])
            ?? stringValue(dict["title"])
            ?? "未命名流水线"
        let summary = stringValue(dict["summary"])
            ?? stringValue(dict["description"])
            ?? ""

        let rawSteps = (dict["steps"] as? [Any])
            ?? (dict["pipeline"] as? [Any])
            ?? (dict["tools"] as? [Any])
            ?? []
        let steps = rawSteps.compactMap { step(from: $0) }
        guard !steps.isEmpty else { return nil }

        let policyRaw = stringValue(dict["onError"]) ?? stringValue(dict["errorPolicy"]) ?? "stop"
        let policy: PipelineErrorPolicy = (policyRaw == "continue" || policyRaw == "skip")
            ? .continueOnError : .stop

        return ToolPipeline(
            id: UUID(),
            name: name,
            summary: summary,
            steps: Array(steps.prefix(max(1, maxSteps))),
            onError: policy,
            createdAt: Date(),
            updatedAt: Date()
        )
    }

    private static func step(from any: Any) -> PipelineStep? {
        guard let dict = any as? [String: Any] else { return nil }
        let alias = stringValue(dict["alias"])
            ?? stringValue(dict["id"])
            ?? stringValue(dict["name"])
            ?? ""
        let tool = stringValue(dict["tool"])
            ?? stringValue(dict["name"])
            ?? stringValue(dict["function"])
            ?? ""
        guard !alias.isEmpty, !tool.isEmpty else { return nil }

        let argsDict = (dict["args"] as? [String: Any])
            ?? (dict["arguments"] as? [String: Any])
            ?? [:]
        var args: [String: PipelineValue] = [:]
        for (key, raw) in argsDict {
            if let value = value(from: raw) { args[key] = value }
        }
        let note = stringValue(dict["note"]) ?? stringValue(dict["desc"]) ?? ""

        return PipelineStep(
            id: UUID(),
            alias: alias,
            tool: tool,
            args: args,
            note: note
        )
    }

    /// args 的值支持两种写法：
    ///   "张三"                                  -> 字面量
    ///   {"$literal":"张三"}                     -> 字面量
    ///   {"$fromStep":"a","path":["result","x"],"fallback":""}
    ///   {"$fromInput":"phone","path":[],"fallback":""}
    private static func value(from any: Any) -> PipelineValue? {
        if let text = any as? String {
            return PipelineValue.literal(text)
        }
        if let number = any as? NSNumber {
            return PipelineValue.literal(number.stringValue)
        }
        guard let dict = any as? [String: Any] else { return nil }

        let path = stringArray(dict["path"])
        let fallback = stringValue(dict["fallback"]) ?? ""

        if let literal = dict["$literal"] {
            return PipelineValue.literal(stringValue(literal) ?? "")
        }
        if let alias = stringValue(dict["$fromStep"]) ?? stringValue(dict["fromStep"]) {
            return PipelineValue.fromStep(alias, path: path, fallback: fallback)
        }
        if let key = stringValue(dict["$fromInput"]) ?? stringValue(dict["fromInput"]) {
            return PipelineValue.fromInput(key, path: path, fallback: fallback)
        }
        return nil
    }

    private static func stringValue(_ any: Any?) -> String? {
        guard let any else { return nil }
        if let text = any as? String { return text }
        if let number = any as? NSNumber { return number.stringValue }
        return nil
    }

    private static func stringArray(_ any: Any?) -> [String] {
        guard let array = any as? [Any] else { return [] }
        return array.compactMap { stringValue($0) }
    }

    /// 截取文本中第一段完整 JSON 对象，跳过围栏与前后解释文字。
    private static func jsonObject(in text: String) -> [String: Any]? {
        guard let start = text.firstIndex(of: "{") else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var end: String.Index?
        for index in text[start...].indices {
            let ch = text[index]
            if inString {
                if escaped { escaped = false }
                else if ch == "\\" { escaped = true }
                else if ch == "\"" { inString = false }
                continue
            }
            if ch == "\"" { inString = true }
            else if ch == "{" { depth += 1 }
            else if ch == "}" {
                depth -= 1
                if depth == 0 { end = index; break }
            }
        }
        guard let end else { return nil }
        let candidate = String(text[start...end])
        guard let data = candidate.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: Any] else { return nil }
        return dict
    }
}

// MARK: - Function Calling 定义（让模型产出可解析的流水线）

enum PipelineSchema {

    private static func string(_ desc: String) -> [String: Any] {
        ["type": "string", "description": desc]
    }

    private static func refObject() -> [String: Any] {
        let properties: [String: Any] = [
            "$literal": string("字面量字符串"),
            "$fromStep": string("来源步骤的 alias"),
            "$fromInput": string("流水线输入的 key"),
            "path": [
                "type": "array",
                "items": ["type": "string"],
                "description": "逐层键名，数组下标写成十进制字符串"
            ],
            "fallback": string("取不到值时使用")
        ]
        return ["type": "object", "properties": properties]
    }

    private static func argValue() -> [String: Any] {
        let stringSchema: [String: Any] = ["type": "string"]
        return [
            "description": "字面量字符串，或引用上一步 / 输入的对象",
            "oneOf": [stringSchema, refObject()]
        ]
    }

    private static func stepObject() -> [String: Any] {
        let properties: [String: Any] = [
            "alias": string("本步骤唯一短名，供下游引用"),
            "tool": string("已有工具的完整名称"),
            "note": string("本步骤用途说明"),
            "args": [
                "type": "object",
                "description": "参数名到参数值的映射",
                "additionalProperties": argValue()
            ]
        ]
        return [
            "type": "object",
            "properties": properties,
            "required": ["alias", "tool", "args"]
        ]
    }

    private static func parameters() -> [String: Any] {
        let properties: [String: Any] = [
            "name": string("流水线名称"),
            "summary": string("这条流水线做什么"),
            "onError": ["type": "string", "enum": ["stop", "continue"], "description": "失败时停止或跳过继续"],
            "steps": ["type": "array", "description": "按顺序执行的步骤，至少一步", "items": stepObject()]
        ]
        return [
            "type": "object",
            "properties": properties,
            "required": ["name", "steps"]
        ]
    }

    /// 生成 OpenAI 兼容的 tools 数组元素，可与 PluginStore.toolDefinitions() 合并。
    static func toolDefinition() -> [String: Any] {
        let function: [String: Any] = [
            "name": "run_tool_pipeline",
            "description": "把多个已存在的工具串成一条流水线：上一步的输出可以注入下一步的参数。" +
                "仅在用户明确要求连续执行多个工具时使用；工具名必须使用已暴露的工具名。",
            "parameters": parameters()
        ]
        return ["type": "function", "function": function]
    }
}
