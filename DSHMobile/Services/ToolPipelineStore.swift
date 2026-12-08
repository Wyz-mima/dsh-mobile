//
//  ToolPipelineStore.swift
//  DSHMobile · 流水线持久化与运行协调（@MainActor）
//
//  仅依赖 Foundation / SwiftUI。Swift 5.9 / iOS 17+，不用 iOS 26 API。
//  不引用任何工程内业务类型：工具执行通过注入的 executor 闭包完成。
//
//  接入方式（在 App 启动或 FeaturesHubView.onAppear 调用一次）：
//      ToolPipelineStore.shared.configure { name, args in
//          if name.hasPrefix("native_") {
//              return await NativeToolsService.shared.execute(name: name, args: args)
//          }
//          if MCPServerStore.shared.isMCPTool(name) {
//              return await MCPServerStore.shared.call(name: name, arguments: args)
//          }
//          return ["ok": false, "error": "未识别的工具：\(name)"]
//      }
//
//  所有 UI 状态只在 @MainActor 改写；跨线程取消用 NSLock 保护的盒子。
//

import Foundation
import SwiftUI

// MARK: - 线程安全的取消标记

private final class PipelineCancelBox: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    func mark() {
        lock.lock()
        flag = true
        lock.unlock()
    }

    func reset() {
        lock.lock()
        flag = false
        lock.unlock()
    }

    func value() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }
}

// MARK: - 存储 + 运行协调

@MainActor
final class ToolPipelineStore: ObservableObject {
    static let shared = ToolPipelineStore()

    @Published private(set) var pipelines: [ToolPipeline] = []
    @Published private(set) var runs: [PipelineRun] = []
    @Published private(set) var currentRun: PipelineRun?
    @Published private(set) var liveRecords: [PipelineStepRecord] = []
    @Published private(set) var isRunning = false
    @Published var statusText = ""

    private let pipelineKey = "dsh_tool_pipelines_v1"
    private let runsKey = "dsh_tool_pipeline_runs_v1"
    private let cancelBox = PipelineCancelBox()

    private var executor: PipelineEngine.Executor

    init(executor: @escaping PipelineEngine.Executor = { _, _ in
        ["ok": false, "error": "尚未配置工具执行器，请在功能中心完成接入"]
    }) {
        self.executor = executor
        load()
    }

    // MARK: 配置

    /// 运行时替换工具执行器；不配置时默认返回明确的错误 payload。
    func configure(executor: @escaping PipelineEngine.Executor) {
        self.executor = executor
    }

    // MARK: 持久化

    private func load() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: pipelineKey),
           let list = try? JSONDecoder().decode([ToolPipeline].self, from: data) {
            pipelines = list
        }
        if let data = defaults.data(forKey: runsKey),
           let list = try? JSONDecoder().decode([PipelineRun].self, from: data) {
            runs = Array(list.prefix(20))
        }
    }

    private func savePipelines() {
        guard let data = try? JSONEncoder().encode(pipelines) else { return }
        UserDefaults.standard.set(data, forKey: pipelineKey)
    }

    private func saveRuns() {
        guard let data = try? JSONEncoder().encode(Array(runs.prefix(20))) else { return }
        UserDefaults.standard.set(data, forKey: runsKey)
    }

    // MARK: 流水线 CRUD

    @discardableResult
    func upsert(_ pipeline: ToolPipeline) -> ToolPipeline {
        var item = pipeline
        item.updatedAt = Date()
        if let index = pipelines.firstIndex(where: { $0.id == item.id }) {
            pipelines[index] = item
        } else {
            pipelines.insert(item, at: 0)
        }
        savePipelines()
        return item
    }

    func delete(_ id: UUID) {
        pipelines.removeAll { $0.id == id }
        savePipelines()
    }

    func duplicate(_ id: UUID) {
        guard let source = pipelines.first(where: { $0.id == id }) else { return }
        let copy = ToolPipeline(
            id: UUID(),
            name: source.name + " 副本",
            summary: source.summary,
            steps: source.steps.map { step in
                PipelineStep(
                    id: UUID(),
                    alias: step.alias,
                    tool: step.tool,
                    args: step.args,
                    note: step.note
                )
            },
            onError: source.onError,
            createdAt: Date(),
            updatedAt: Date()
        )
        upsert(copy)
    }

    func clearRuns() {
        runs = []
        currentRun = nil
        liveRecords = []
        saveRuns()
    }

    // MARK: 运行

    @discardableResult
    func run(pipeline: ToolPipeline, input: [String: Any]) async -> PipelineRun {
        guard !isRunning else {
            statusText = "已有流水线在执行"
            return currentRun ?? PipelineRun(
                id: UUID(),
                pipelineID: pipeline.id,
                pipelineName: pipeline.name,
                startedAt: Date(),
                finishedAt: nil,
                elapsedMS: 0,
                status: .cancelled,
                inputJSON: "{}",
                records: []
            )
        }

        isRunning = true
        statusText = "准备执行…"
        currentRun = nil
        liveRecords = []
        cancelBox.reset()

        defer { isRunning = false }

        let result = await PipelineEngine.run(
            pipeline: pipeline,
            input: input,
            executor: executor,
            isCancelled: { [weak cancelBox] in cancelBox?.value() ?? false },
            onStep: { [weak self] record in
                Task { @MainActor [weak self] in
                    self?.liveRecords.append(record)
                }
            }
        )

        currentRun = result
        runs.insert(result, at: 0)
        if runs.count > 20 { runs.removeLast() }
        saveRuns()
        statusText = result.status.label
        return result
    }

    /// 直接把模型输出的 JSON 文本解析成流水线并执行；解析失败给出可读状态。
    @discardableResult
    func run(modelText: String, input: [String: Any]) async -> PipelineRun? {
        guard let pipeline = PipelineParser.parse(modelText) else {
            statusText = "未能从模型输出中解析出流水线"
            return nil
        }
        guard pipeline.validationErrors.isEmpty else {
            statusText = "流水线定义有误：" + pipeline.validationErrors.first!
            return nil
        }
        return await run(pipeline: pipeline, input: input)
    }

    func cancel() {
        cancelBox.mark()
        statusText = "正在停止…"
    }
}
