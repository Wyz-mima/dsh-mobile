import Foundation
import SwiftUI
import UIKit
import UserNotifications
import AVFoundation

// MARK: - 数据模型（全部带 ShortcutFlow 前缀，避免全局命名空间冲突）

/// 动作类型：全部为本地可执行动作，无需真实「快捷指令」授权
enum ShortcutFlowActionKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case openURL
    case copyText
    case notify
    case timer
    case speak
    case delay

    var id: String { rawValue }

    /// 展示名称
    var shortcutFlowTitle: String {
        switch self {
        case .openURL:  return "打开链接"
        case .copyText: return "复制文本"
        case .notify:   return "发送通知"
        case .timer:    return "倒计时"
        case .speak:    return "语音播报"
        case .delay:    return "延迟等待"
        }
    }

    /// 系统图标
    var shortcutFlowSymbol: String {
        switch self {
        case .openURL:  return "safari"
        case .copyText: return "doc.on.doc"
        case .notify:   return "bell.badge"
        case .timer:    return "timer"
        case .speak:    return "waveform"
        case .delay:    return "hourglass"
        }
    }

    /// 主题色（十六进制）
    var shortcutFlowColorHex: String {
        switch self {
        case .openURL:  return "007AFF"
        case .copyText: return "34C759"
        case .notify:   return "FF9500"
        case .timer:    return "FF3B30"
        case .speak:    return "AF52DE"
        case .delay:    return "8E8E93"
        }
    }

    /// 该动作是否需要填写文本内容
    var shortcutFlowNeedsText: Bool {
        switch self {
        case .openURL, .copyText, .notify, .speak: return true
        case .timer, .delay: return false
        }
    }

    /// 该动作是否需要填写秒数
    var shortcutFlowNeedsSeconds: Bool {
        switch self {
        case .timer, .delay: return true
        case .openURL, .copyText, .notify, .speak: return false
        }
    }

    /// 默认文本内容
    var shortcutFlowDefaultText: String {
        switch self {
        case .openURL:  return "https://example.com"
        case .copyText: return "要复制的文本"
        case .notify:   return "来自 ShortcutFlow 的提醒"
        case .speak:    return "你好，这是语音播报"
        case .timer, .delay: return ""
        }
    }
}

/// 触发器种类（本地定义，无需系统捷径授权）
enum ShortcutFlowTriggerKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case manual
    case appLaunch
    case daily
    case interval

    var id: String { rawValue }

    var shortcutFlowTitle: String {
        switch self {
        case .manual:    return "手动触发"
        case .appLaunch: return "App 启动时"
        case .daily:     return "每天定时"
        case .interval:  return "周期循环"
        }
    }

    var shortcutFlowSymbol: String {
        switch self {
        case .manual:    return "hand.tap"
        case .appLaunch: return "app.badge"
        case .daily:     return "clock"
        case .interval:  return "repeat"
        }
    }
}

/// 触发器配置：用结构体承载参数，避免带关联值枚举的 Codable 复杂度
struct ShortcutFlowTrigger: Codable, Identifiable, Hashable {
    var id: UUID
    var kind: ShortcutFlowTriggerKind
    var hour: Int
    var minute: Int
    var intervalMinutes: Int

    init(
        kind: ShortcutFlowTriggerKind = .manual,
        hour: Int = 9,
        minute: Int = 0,
        intervalMinutes: Int = 60,
        id: UUID = UUID()
    ) {
        // 带默认值的参数均置于尾部，调用时按声明顺序传参
        self.id = id
        self.kind = kind
        self.hour = hour
        self.minute = minute
        self.intervalMinutes = intervalMinutes
    }

    /// 可读描述
    var shortcutFlowDescription: String {
        switch kind {
        case .manual:
            return "点击「试运行」按钮时执行"
        case .appLaunch:
            return "每次打开 App 时执行"
        case .daily:
            return String(format: "每天 %02d:%02d 执行", hour, minute)
        case .interval:
            return String(format: "每 %d 分钟执行一次", intervalMinutes)
        }
    }
}

/// 单个动作节点
struct ShortcutFlowAction: Codable, Identifiable, Hashable {
    let id: UUID
    var kind: ShortcutFlowActionKind
    var title: String
    var text: String
    var seconds: Double
    var isEnabled: Bool
    var note: String

    init(
        kind: ShortcutFlowActionKind,
        title: String = "",
        text: String = "",
        seconds: Double = 3,
        isEnabled: Bool = true,
        note: String = "",
        id: UUID = UUID()
    ) {
        // 带默认值的参数均置于尾部，调用时按声明顺序传参
        self.id = id
        self.kind = kind
        self.title = title.isEmpty ? kind.shortcutFlowTitle : title
        self.text = text.isEmpty ? kind.shortcutFlowDefaultText : text
        self.seconds = seconds
        self.isEnabled = isEnabled
        self.note = note
    }
}

/// 流程模板：一组有序动作 + 触发器
struct ShortcutFlowTemplate: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var note: String
    var symbol: String
    var colorHex: String
    var actions: [ShortcutFlowAction]
    var trigger: ShortcutFlowTrigger
    var createdAt: Date
    var updatedAt: Date
    var runCount: Int

    init(
        name: String,
        note: String = "",
        symbol: String = "workflow",
        colorHex: String = "5E5CE6",
        actions: [ShortcutFlowAction] = [],
        trigger: ShortcutFlowTrigger = ShortcutFlowTrigger(),
        id: UUID = UUID(),
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        runCount: Int = 0
    ) {
        // 带默认值的参数均置于尾部，调用时按声明顺序传参
        self.id = id
        self.name = name
        self.note = note
        self.symbol = symbol
        self.colorHex = colorHex
        self.actions = actions
        self.trigger = trigger
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.runCount = runCount
    }

    /// 已启用动作数量
    var shortcutFlowEnabledCount: Int {
        actions.filter { $0.isEnabled }.count
    }
}

/// 单条日志的执行状态
enum ShortcutFlowLogStatus: String, Codable, Hashable {
    case running
    case success
    case failure
    case skipped

    var shortcutFlowSymbol: String {
        switch self {
        case .running: return "circle.dashed"
        case .success: return "checkmark.circle.fill"
        case .failure: return "xmark.circle.fill"
        case .skipped: return "minus.circle"
        }
    }
}

/// 执行日志条目
struct ShortcutFlowLogEntry: Codable, Identifiable, Hashable {
    let id: UUID
    let runId: UUID
    let templateId: UUID
    let templateName: String
    let actionId: UUID
    let actionTitle: String
    let actionKind: ShortcutFlowActionKind
    let status: ShortcutFlowLogStatus
    let message: String
    let timestamp: Date
    let duration: TimeInterval

    init(
        runId: UUID,
        templateId: UUID,
        templateName: String,
        actionId: UUID,
        actionTitle: String,
        actionKind: ShortcutFlowActionKind,
        status: ShortcutFlowLogStatus,
        message: String,
        duration: TimeInterval = 0,
        id: UUID = UUID(),
        timestamp: Date = Date()
    ) {
        // 带默认值的参数均置于尾部，调用时按声明顺序传参
        self.id = id
        self.runId = runId
        self.templateId = templateId
        self.templateName = templateName
        self.actionId = actionId
        self.actionTitle = actionTitle
        self.actionKind = actionKind
        self.status = status
        self.message = message
        self.duration = duration
        self.timestamp = timestamp
    }
}

// MARK: - 核心逻辑层

/// ShortcutFlowCore：动作链编排 + 触发器 + 试运行日志，全部本地持久化
final class ShortcutFlowCore: ObservableObject {

    static let shared = ShortcutFlowCore()

    @Published var templates: [ShortcutFlowTemplate] = []
    @Published var logs: [ShortcutFlowLogEntry] = []
    @Published var isRunning: Bool = false
    @Published var currentRunId: UUID?
    @Published var notificationAuthorized: Bool = false
    @Published var searchText: String = ""
    @Published var selectedTemplateId: UUID?

    private let templatesKey = "ShortcutFlow.templates.v1"
    private let logsKey = "ShortcutFlow.logs.v1"
    private let maxLogCount = 200
    private let defaults = UserDefaults.standard
    private let synthesizer = AVSpeechSynthesizer()

    private init() {
        loadTemplates()
        loadLogs()
        refreshNotificationStatus()
        if templates.isEmpty {
            templates = ShortcutFlowCore.shortcutFlowSeedTemplates()
            saveTemplates()
        }
    }

    // MARK: - 持久化

    private func loadTemplates() {
        guard let data = defaults.data(forKey: templatesKey) else { return }
        if let decoded = try? JSONDecoder().decode([ShortcutFlowTemplate].self, from: data) {
            templates = decoded
        }
    }

    private func saveTemplates() {
        if let data = try? JSONEncoder().encode(templates) {
            defaults.set(data, forKey: templatesKey)
        }
    }

    private func loadLogs() {
        guard let data = defaults.data(forKey: logsKey) else { return }
        if let decoded = try? JSONDecoder().decode([ShortcutFlowLogEntry].self, from: data) {
            logs = decoded
        }
    }

    private func saveLogs() {
        let trimmed = Array(logs.prefix(maxLogCount))
        if let data = try? JSONEncoder().encode(trimmed) {
            defaults.set(data, forKey: logsKey)
        }
    }

    // MARK: - 模板增删改

    func shortcutFlowAddTemplate(name: String) -> ShortcutFlowTemplate {
        let template = ShortcutFlowTemplate(name: name.isEmpty ? "未命名流程" : name)
        templates.append(template)
        selectedTemplateId = template.id
        saveTemplates()
        return template
    }

    func shortcutFlowUpdateTemplate(_ template: ShortcutFlowTemplate) {
        guard let index = templates.firstIndex(where: { $0.id == template.id }) else { return }
        var updated = template
        updated.updatedAt = Date()
        templates[index] = updated
        saveTemplates()
    }

    func shortcutFlowDeleteTemplate(id: UUID) {
        templates.removeAll { $0.id == id }
        if selectedTemplateId == id { selectedTemplateId = nil }
        saveTemplates()
    }

    func shortcutFlowDuplicateTemplate(id: UUID) {
        guard let source = templates.first(where: { $0.id == id }) else { return }
        var copy = source
        copy.id = UUID()
        copy.name = source.name + " 副本"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        copy.runCount = 0
        templates.append(copy)
        selectedTemplateId = copy.id
        saveTemplates()
    }

    /// 按搜索文本过滤模板
    func shortcutFlowFilteredTemplates() -> [ShortcutFlowTemplate] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return templates }
        return templates.filter { template in
            template.name.localizedCaseInsensitiveContains(query)
                || template.note.localizedCaseInsensitiveContains(query)
                || template.actions.contains { $0.title.localizedCaseInsensitiveContains(query) }
        }
    }

    // MARK: - 动作节点编辑

    func shortcutFlowAddAction(to templateId: UUID, kind: ShortcutFlowActionKind) {
        guard let index = templates.firstIndex(where: { $0.id == templateId }) else { return }
        let action = ShortcutFlowAction(kind: kind)
        templates[index].actions.append(action)
        templates[index].updatedAt = Date()
        saveTemplates()
    }

    func shortcutFlowUpdateAction(templateId: UUID, action: ShortcutFlowAction) {
        guard let tIndex = templates.firstIndex(where: { $0.id == templateId }) else { return }
        guard let aIndex = templates[tIndex].actions.firstIndex(where: { $0.id == action.id }) else { return }
        templates[tIndex].actions[aIndex] = action
        templates[tIndex].updatedAt = Date()
        saveTemplates()
    }

    func shortcutFlowDeleteAction(templateId: UUID, actionId: UUID) {
        guard let tIndex = templates.firstIndex(where: { $0.id == templateId }) else { return }
        templates[tIndex].actions.removeAll { $0.id == actionId }
        templates[tIndex].updatedAt = Date()
        saveTemplates()
    }

    func shortcutFlowMoveAction(templateId: UUID, fromOffsets: IndexSet, to offset: Int) {
        guard let tIndex = templates.firstIndex(where: { $0.id == templateId }) else { return }
        templates[tIndex].actions.move(fromOffsets: fromOffsets, toOffset: offset)
        templates[tIndex].updatedAt = Date()
        saveTemplates()
    }

    func shortcutFlowMoveActionUp(templateId: UUID, actionId: UUID) {
        guard let tIndex = templates.firstIndex(where: { $0.id == templateId }) else { return }
        let actions = templates[tIndex].actions
        guard let index = actions.firstIndex(where: { $0.id == actionId }), index > 0 else { return }
        templates[tIndex].actions.swapAt(index, index - 1)
        templates[tIndex].updatedAt = Date()
        saveTemplates()
    }

    func shortcutFlowMoveActionDown(templateId: UUID, actionId: UUID) {
        guard let tIndex = templates.firstIndex(where: { $0.id == templateId }) else { return }
        let actions = templates[tIndex].actions
        guard let index = actions.firstIndex(where: { $0.id == actionId }),
              index < actions.count - 1 else { return }
        templates[tIndex].actions.swapAt(index, index + 1)
        templates[tIndex].updatedAt = Date()
        saveTemplates()
    }

    // MARK: - 通知权限（回调式 API，优雅降级）

    /// 刷新通知授权状态
    func refreshNotificationStatus() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            let granted = (settings.authorizationStatus == .authorized)
                || (settings.authorizationStatus == .provisional)
            DispatchQueue.main.async {
                self?.notificationAuthorized = granted
            }
        }
    }

    /// 请求通知权限；拒绝后动作自动降级，不影响流程继续
    func shortcutFlowRequestNotificationPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await withCheckedContinuation { (cont: CheckedContinuation<UNNotificationSettings, Never>) in
            center.getNotificationSettings { s in cont.resume(returning: s) }
        }
        switch settings.authorizationStatus {
        case .authorized, .provisional:
            await MainActor.run { self.notificationAuthorized = true }
            return true
        case .denied:
            await MainActor.run { self.notificationAuthorized = false }
            return false
        case .notDetermined:
            let granted = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                center.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
                    cont.resume(returning: ok)
                }
            }
            await MainActor.run { self.notificationAuthorized = granted }
            return granted
        @unknown default:
            await MainActor.run { self.notificationAuthorized = false }
            return false
        }
    }

    // MARK: - 试运行（顺序执行 + 日志）

    /// 顺序执行一个模板的全部启用动作，逐步写入日志
    @MainActor
    func shortcutFlowRunTemplate(id: UUID) async {
        guard let template = templates.first(where: { $0.id == id }) else { return }
        guard !isRunning else { return }

        isRunning = true
        let runId = UUID()
        currentRunId = runId
        defer {
            isRunning = false
            currentRunId = nil
        }

        // 先确认通知权限（不影响其他动作）
        if template.actions.contains(where: { $0.kind == .notify && $0.isEnabled }) {
            _ = await shortcutFlowRequestNotificationPermission()
        }

        let enabledActions = template.actions.filter { $0.isEnabled }
        guard !enabledActions.isEmpty else {
            appendLog(
                runId: runId,
                template: template,
                action: nil,
                status: .skipped,
                message: "流程中没有启用的动作"
            )
            bumpRunCount(id: id)
            return
        }

        for action in enabledActions {
            appendLog(
                runId: runId,
                template: template,
                action: action,
                status: .running,
                message: "开始执行「\(action.title)」"
            )
            let start = Date()
            let result = await shortcutFlowExecute(action: action)
            let elapsed = Date().timeIntervalSince(start)
            appendLog(
                runId: runId,
                template: template,
                action: action,
                status: result.success ? .success : .failure,
                message: result.message,
                duration: elapsed
            )
        }

        bumpRunCount(id: id)
    }

    /// 执行单个动作，返回结果描述
    @MainActor
    private func shortcutFlowExecute(action: ShortcutFlowAction) async -> (success: Bool, message: String) {
        switch action.kind {
        case .openURL:
            guard let url = URL(string: action.text), url.scheme != nil else {
                return (false, "链接无效：\(action.text)")
            }
            let opened = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                UIApplication.shared.open(url, options: [:]) { ok in
                    cont.resume(returning: ok)
                }
            }
            return (opened, opened ? "已打开 \(action.text)" : "系统未能打开链接（已降级记录）")

        case .copyText:
            UIPasteboard.general.string = action.text
            return (true, "已复制到剪贴板：\(action.text)")

        case .timer:
            let waitSeconds = max(0, action.seconds)
            if waitSeconds > 0 {
                try? await Task.sleep(nanoseconds: UInt64(waitSeconds * 1_000_000_000))
            }
            return (true, "倒计时 \(Int(waitSeconds)) 秒结束")

        case .notify:
            let granted = await shortcutFlowRequestNotificationPermission()
            guard granted else {
                return (false, "通知权限未授予，已优雅降级（动作跳过）")
            }
            let content = UNMutableNotificationContent()
            content.title = "ShortcutFlow"
            content.body = action.text
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, action.seconds),
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: trigger
            )
            let added = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                UNUserNotificationCenter.current().add(request) { error in
                    cont.resume(returning: error == nil)
                }
            }
            return added
                ? (true, "已安排本地通知：\(action.text)")
                : (false, "通知安排失败，已降级记录")

        case .speak:
            let utterance = AVSpeechUtterance(string: action.text)
            utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate
            synthesizer.stopSpeaking(at: .immediate)
            synthesizer.speak(utterance)
            return (true, "开始播报：\(action.text)")

        case .delay:
            let waitSeconds = max(0, action.seconds)
            if waitSeconds > 0 {
                try? await Task.sleep(nanoseconds: UInt64(waitSeconds * 1_000_000_000))
            }
            return (true, "已等待 \(Int(waitSeconds)) 秒")
        }
    }

    private func bumpRunCount(id: UUID) {
        guard let index = templates.firstIndex(where: { $0.id == id }) else { return }
        templates[index].runCount += 1
        templates[index].updatedAt = Date()
        saveTemplates()
    }

    private func appendLog(
        runId: UUID,
        template: ShortcutFlowTemplate,
        action: ShortcutFlowAction?,
        status: ShortcutFlowLogStatus,
        message: String,
        duration: TimeInterval = 0
    ) {
        let entry = ShortcutFlowLogEntry(
            runId: runId,
            templateId: template.id,
            templateName: template.name,
            actionId: action?.id ?? UUID(),
            actionTitle: action?.title ?? "流程",
            actionKind: action?.kind ?? .delay,
            status: status,
            message: message,
            duration: duration
        )
        logs.insert(entry, at: 0)
        if logs.count > maxLogCount {
            logs = Array(logs.prefix(maxLogCount))
        }
        saveLogs()
    }

    func shortcutFlowClearLogs() {
        logs.removeAll()
        saveLogs()
    }

    func shortcutFlowLogs(for runId: UUID) -> [ShortcutFlowLogEntry] {
        logs.filter { $0.runId == runId }
    }

    // MARK: - 统计

    /// 总运行次数
    var shortcutFlowTotalRuns: Int {
        templates.reduce(0) { $0 + $1.runCount }
    }

    /// 日志成功率
    var shortcutFlowSuccessRate: Double {
        let finished = logs.filter { $0.status == .success || $0.status == .failure }
        guard !finished.isEmpty else { return 0 }
        let success = finished.filter { $0.status == .success }.count
        return Double(success) / Double(finished.count)
    }

    /// 全部动作数量
    var shortcutFlowTotalActions: Int {
        templates.reduce(0) { $0 + $1.actions.count }
    }

    // MARK: - 默认示例模板

    private static func shortcutFlowSeedTemplates() -> [ShortcutFlowTemplate] {
        let morning = ShortcutFlowTemplate(
            name: "晨间启动流",
            note: "播报问候并复制今日清单",
            symbol: "sunrise",
            colorHex: "FF9500",
            actions: [
                ShortcutFlowAction(kind: .speak, text: "早上好，开始新的一天"),
                ShortcutFlowAction(kind: .copyText, text: "今日清单：1. 审阅 2. 编码 3. 复盘"),
                ShortcutFlowAction(kind: .notify, text: "晨间流程已完成")
            ],
            trigger: ShortcutFlowTrigger(kind: .daily, hour: 8, minute: 0)
        )
        let focus = ShortcutFlowTemplate(
            name: "专注开始",
            note: "延迟后播报进入专注",
            symbol: "target",
            colorHex: "5E5CE6",
            actions: [
                ShortcutFlowAction(kind: .delay, seconds: 2),
                ShortcutFlowAction(kind: .timer, seconds: 5),
                ShortcutFlowAction(kind: .speak, text: "专注时间开始")
            ],
            trigger: ShortcutFlowTrigger(kind: .manual)
        )
        let openLink = ShortcutFlowTemplate(
            name: "打开工作台",
            note: "打开常用链接并记录",
            symbol: "link",
            colorHex: "34C759",
            actions: [
                ShortcutFlowAction(kind: .openURL, text: "https://example.com"),
                ShortcutFlowAction(kind: .copyText, text: "工作台已打开")
            ],
            trigger: ShortcutFlowTrigger(kind: .manual)
        )
        return [morning, focus, openLink]
    }
}
