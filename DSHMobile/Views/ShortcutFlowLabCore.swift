import Foundation

/// 每个枚举成员代表一个 Shortcuts 风格动作。全部为演示数据，
/// 不涉及 Shortcuts / Intents 框架，因此零权限即可运行。
enum ShortcutFlowLabActionKind: String, Codable, CaseIterable, Identifiable {
    case openApp
    case sendMessage
    case setTimer
    case getWeather
    case playMusic
    case toggleWiFi
    case takeNote
    case speakText

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openApp:     return "打开 App"
        case .sendMessage: return "发送消息"
        case .setTimer:    return "设置计时器"
        case .getWeather:  return "获取天气"
        case .playMusic:   return "播放音乐"
        case .toggleWiFi:  return "切换 Wi-Fi"
        case .takeNote:    return "新建备忘录"
        case .speakText:   return "朗读文本"
        }
    }

    var symbol: String {
        switch self {
        case .openApp:     return "app.badge"
        case .sendMessage: return "message.fill"
        case .setTimer:    return "timer"
        case .getWeather:  return "cloud.sun.fill"
        case .playMusic:   return "music.note"
        case .toggleWiFi:  return "wifi"
        case .takeNote:    return "note.text"
        case .speakText:   return "speaker.wave.2.fill"
        }
    }

    /// 颜色键，View 层据此映射到 SwiftUI 系统色，Core 层不依赖 SwiftUI。
    var tintKey: String {
        switch self {
        case .openApp, .takeNote:      return "blue"
        case .sendMessage, .speakText: return "green"
        case .setTimer, .toggleWiFi:   return "orange"
        case .getWeather, .playMusic:  return "purple"
        }
    }

    var paramLabel: String {
        switch self {
        case .openApp:     return "App 名称"
        case .sendMessage: return "收件人 / 内容"
        case .setTimer:    return "时长（分钟）"
        case .getWeather:  return "城市"
        case .playMusic:   return "歌单 / 歌曲"
        case .toggleWiFi:  return "目标状态"
        case .takeNote:    return "标题"
        case .speakText:   return "朗读内容"
        }
    }

    var defaultParam: String {
        switch self {
        case .openApp:     return "地图"
        case .sendMessage: return "家人：我到家了"
        case .setTimer:    return "25"
        case .getWeather:  return "北京"
        case .playMusic:   return "专注歌单"
        case .toggleWiFi:  return "关闭"
        case .takeNote:    return "今日待办"
        case .speakText:   return "该休息一下了"
        }
    }
}

struct ShortcutFlowLabAction: Codable, Identifiable, Hashable {
    var id: UUID
    var kind: ShortcutFlowLabActionKind
    var param: String
    var isEnabled: Bool

    init(id: UUID = UUID(),
         kind: ShortcutFlowLabActionKind,
         param: String? = nil,
         isEnabled: Bool = true) {
        self.id = id
        self.kind = kind
        self.param = param ?? kind.defaultParam
        self.isEnabled = isEnabled
    }
}

struct ShortcutFlowLabFlow: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var icon: String
    var actions: [ShortcutFlowLabAction]
    var createdAt: Date
}

struct ShortcutFlowLabExport: Codable {
    var format: String
    var version: Int
    var exportedAt: Date
    var flows: [ShortcutFlowLabFlow]
}

final class ShortcutFlowLabCore: ObservableObject {
    @Published var flows: [ShortcutFlowLabFlow]
    @Published var selectedFlowID: UUID?
    @Published var simulationLog: [String]
    @Published var toastMessage: String?

    private static let storageKey = "ShortcutFlowLab.flows.v1"
    private static let exportFormat = "ShortcutFlowLab"

    init() {
        let loaded = ShortcutFlowLabCore.loadFlows() ?? ShortcutFlowLabCore.makeSeedFlows()
        self.flows = loaded
        self.selectedFlowID = loaded.first?.id
        self.simulationLog = []
        self.toastMessage = nil
    }

    var selectedFlow: ShortcutFlowLabFlow? {
        flows.first { $0.id == selectedFlowID }
    }

    func selectFlow(id: UUID) {
        selectedFlowID = id
        simulationLog = []
    }

    func addFlow(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "未命名流程" : trimmed
        let flow = ShortcutFlowLabFlow(id: UUID(), name: finalName, icon: "bolt.fill", actions: [], createdAt: Date())
        flows.append(flow)
        selectedFlowID = flow.id
        persist()
        showToast("已创建流程「\(finalName)」")
    }

    func deleteFlow(id: UUID) {
        guard let index = flows.firstIndex(where: { $0.id == id }) else { return }
        flows.remove(at: index)
        if selectedFlowID == id {
            selectedFlowID = flows.first?.id
        }
        simulationLog = []
        persist()
        showToast("流程已删除")
    }

    func duplicateFlow(id: UUID) {
        guard let source = flows.first(where: { $0.id == id }) else { return }
        var copy = source
        copy.id = UUID()
        copy.name = source.name + " 副本"
        copy.createdAt = Date()
        flows.append(copy)
        selectedFlowID = copy.id
        persist()
        showToast("已复制流程")
    }

    func updateFlowName(_ name: String) {
        guard let index = flows.firstIndex(where: { $0.id == selectedFlowID }) else { return }
        flows[index].name = name
        persist()
    }

    func addAction(kind: ShortcutFlowLabActionKind) {
        guard let index = flows.firstIndex(where: { $0.id == selectedFlowID }) else {
            showToast("请先选择一个流程")
            return
        }
        let action = ShortcutFlowLabAction(kind: kind)
        flows[index].actions.append(action)
        persist()
        showToast("已添加动作：\(kind.displayName)")
    }

    func removeAction(id: UUID) {
        guard let flowIndex = flows.firstIndex(where: { $0.id == selectedFlowID }) else { return }
        guard let actionIndex = flows[flowIndex].actions.firstIndex(where: { $0.id == id }) else { return }
        flows[flowIndex].actions.remove(at: actionIndex)
        persist()
    }

    func moveAction(id: UUID, offset: Int) {
        guard let flowIndex = flows.firstIndex(where: { $0.id == selectedFlowID }) else { return }
        var actions = flows[flowIndex].actions
        guard let from = actions.firstIndex(where: { $0.id == id }) else { return }
        let to = from + offset
        guard to >= 0, to < actions.count else { return }
        let moved = actions.remove(at: from)
        actions.insert(moved, at: to)
        flows[flowIndex].actions = actions
        persist()
    }

    func toggleAction(id: UUID) {
        guard let flowIndex = flows.firstIndex(where: { $0.id == selectedFlowID }) else { return }
        guard let actionIndex = flows[flowIndex].actions.firstIndex(where: { $0.id == id }) else { return }
        flows[flowIndex].actions[actionIndex].isEnabled.toggle()
        persist()
    }

    func updateActionParam(id: UUID, param: String) {
        guard let flowIndex = flows.firstIndex(where: { $0.id == selectedFlowID }) else { return }
        guard let actionIndex = flows[flowIndex].actions.firstIndex(where: { $0.id == id }) else { return }
        flows[flowIndex].actions[actionIndex].param = param
        persist()
    }

    func runSimulation() {
        guard let flow = selectedFlow else {
            showToast("请先选择一个流程")
            return
        }
        var log: [String] = ["▶️ 开始运行「\(flow.name)」"]
        for (index, action) in flow.actions.enumerated() {
            let step = index + 1
            if action.isEnabled {
                log.append("\(step). \(action.kind.displayName) → \(action.param)")
            } else {
                log.append("\(step). ⏭ 跳过「\(action.kind.displayName)」（已停用）")
            }
        }
        let enabledCount = flow.actions.filter { $0.isEnabled }.count
        log.append("✅ 运行完成，执行 \(enabledCount) / \(flow.actions.count) 个动作")
        simulationLog = log
    }

    func exportJSON() -> String {
        let wrapper = ShortcutFlowLabExport(format: Self.exportFormat, version: 1, exportedAt: Date(), flows: flows)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(wrapper),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    @discardableResult
    func importJSON(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8) else {
            showToast("导入失败：编码错误")
            return false
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let wrapper = try? decoder.decode(ShortcutFlowLabExport.self, from: data),
              wrapper.format == Self.exportFormat,
              !wrapper.flows.isEmpty else {
            showToast("导入失败：格式不匹配")
            return false
        }
        flows = wrapper.flows
        selectedFlowID = flows.first?.id
        simulationLog = []
        persist()
        showToast("已导入 \(flows.count) 条流程")
        return true
    }

    func showToast(_ message: String) {
        toastMessage = message
    }

    func clearToast() {
        toastMessage = nil
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(flows) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    private static func loadFlows() -> [ShortcutFlowLabFlow]? {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode([ShortcutFlowLabFlow].self, from: data)
    }

    private static func makeSeedFlows() -> [ShortcutFlowLabFlow] {
        let morning = ShortcutFlowLabFlow(
            id: UUID(),
            name: "晨间自动化",
            icon: "sunrise.fill",
            actions: [
                ShortcutFlowLabAction(kind: .getWeather, param: "北京"),
                ShortcutFlowLabAction(kind: .speakText, param: "早上好，今天天气不错"),
                ShortcutFlowLabAction(kind: .playMusic, param: "晨间新闻")],
            createdAt: Date()
        )
        let focus = ShortcutFlowLabFlow(
            id: UUID(),
            name: "专注模式启动",
            icon: "target",
            actions: [
                ShortcutFlowLabAction(kind: .toggleWiFi, param: "关闭"),
                ShortcutFlowLabAction(kind: .setTimer, param: "25"),
                ShortcutFlowLabAction(kind: .takeNote, param: "本次专注目标")],
            createdAt: Date()
        )
        return [morning, focus]
    }
}
