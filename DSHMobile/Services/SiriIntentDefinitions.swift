//
//  SiriIntentDefinitions.swift
//  DSHMobile — Siri / App Intents 定义（快捷指令、系统建议、Siri 语音）
//
//  整个文件由 #if canImport(AppIntents) 保护；主视图 SiriIntentsHubView
//  不依赖本文件，sdk 缺少 AppIntents 时本文件为空，仍可独立编译。
//  业务调用统一走 SiriIntentBridge 闭包，默认本地示例数据。
//  编译约束：iOS 17+ / Swift 5.9 / Xcode 16.4（iOS 18.5 SDK）/ 无第三方依赖。
//

#if canImport(AppIntents)

import AppIntents
import Foundation

// MARK: - 1. 发送消息

struct SiriIntentSendMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "发送消息"
    static let description = IntentDescription("向 DSH Mobile 当前会话发送一条消息")

    @Parameter(title: "消息内容")
    var message: String

    init() { message = "" }
    init(message: String) { self.message = message }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = SiriIntentBridge.shared.sendMessage(message)
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - 2. 切换角色

struct SiriIntentSwitchRoleIntent: AppIntent {
    static let title: LocalizedStringResource = "切换角色"
    static let description = IntentDescription("切换 DSH Mobile 当前使用的 AI 角色")

    @Parameter(title: "角色名称")
    var role: String

    init() { role = "" }
    init(role: String) { self.role = role }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = SiriIntentBridge.shared.switchPersona(role)
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - 3. 查询知识库

struct SiriIntentQueryKnowledgeIntent: AppIntent {
    static let title: LocalizedStringResource = "查询知识库"
    static let description = IntentDescription("在本地知识库中检索关键词")

    @Parameter(title: "关键词")
    var keyword: String

    init() { keyword = "" }
    init(keyword: String) { self.keyword = keyword }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = SiriIntentBridge.shared.queryKnowledge(keyword)
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - 4. 新建对话

struct SiriIntentStartSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "新建对话"
    static let description = IntentDescription("新建一个对话，并可指定开场问题")

    @Parameter(title: "开场问题")
    var question: String

    init() { question = "" }
    init(question: String) { self.question = question }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = SiriIntentBridge.shared.newSession(question)
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - App Shortcuts 注册

/// 短语在编译时由 appintentsmetadataprocessor 静态提取，修改后必须重新编译。
/// String 类型参数不支持在语音短语中直接内嵌（DTS 明确说明），
/// 因此这里只用应用名 token，参数由 Siri 在执行时追问。
struct SiriIntentShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SiriIntentSendMessageIntent(),
            phrases: [
                "用 \(.applicationName) 发送消息",
                "通过 \(.applicationName) 发一条消息"
            ],
            shortTitle: "发送消息",
            systemImageName: "paperplane.fill"
        )
        AppShortcut(
            intent: SiriIntentSwitchRoleIntent(),
            phrases: [
                "用 \(.applicationName) 切换角色",
                "在 \(.applicationName) 里换一个角色"
            ],
            shortTitle: "切换角色",
            systemImageName: "person.crop.circle.badge.checkmark"
        )
        AppShortcut(
            intent: SiriIntentQueryKnowledgeIntent(),
            phrases: [
                "用 \(.applicationName) 查询知识库",
                "在 \(.applicationName) 搜一下知识库"
            ],
            shortTitle: "查询知识库",
            systemImageName: "books.vertical"
        )
        AppShortcut(
            intent: SiriIntentStartSessionIntent(),
            phrases: [
                "用 \(.applicationName) 新建对话",
                "在 \(.applicationName) 开一个新会话"
            ],
            shortTitle: "新建对话",
            systemImageName: "plus.bubble"
        )
    }
}

#endif
