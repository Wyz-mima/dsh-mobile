import Foundation
import SwiftUI

// MARK: - 无痕会话 / 退出即焚
// 设计目标：无痕期间的消息只存在于内存，不进入 UserDefaults、不进入长期记忆、不进 RAG。
// 附件可写入系统临时目录（进程结束系统也会清理），焚毁时立刻删除。
// 本文件不修改任何既有类型，只引用 Models.swift 中的 ChatMessage / ChatSession。
@MainActor
final class IncognitoService: ObservableObject {
    static let shared = IncognitoService()

    @Published private(set) var isIncognito = false
    @Published private(set) var sessionID: UUID?
    @Published var messages: [ChatMessage] = []
    @Published private(set) var burnCount = 0

    private var tempDirectory: URL?

    private init() {}

    // 无痕期间：所有 saveSessions()/saveCfg() 调用点都应跳过
    var shouldPersist: Bool { !isIncognito }

    /// 进入无痕会话。返回内存态 ChatSession，UI 可直接作为 current 使用。
    @discardableResult
    func begin() -> ChatSession {
        burn() // 先焚掉上一轮残留
        isIncognito = true
        let session = ChatSession(title: "无痕会话")
        sessionID = session.id
        messages = []
        prepareTempDirectory()
        return session
    }

    /// 退出无痕会话 = 立即焚毁
    func end() {
        burn()
        isIncognito = false
        sessionID = nil
    }

    /// 退出即焚：清空内存消息 + 删除本轮临时附件目录。
    @discardableResult
    func burn() -> Int {
        let n = messages.count
        messages.removeAll()
        if let dir = tempDirectory {
            try? FileManager.default.removeItem(at: dir)
            tempDirectory = nil
        }
        burnCount += 1
        return n
    }

    /// 无痕附件的临时目录（仅无痕期间有效）
    func temporaryDirectory() -> URL? { tempDirectory }

    private func prepareTempDirectory() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dsh-incognito-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempDirectory = url
    }
}
