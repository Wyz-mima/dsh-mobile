//
//  TranslationWorkbenchCore.swift
//  DSHMobile · AI 翻译工作台（数据层）
//
//  仅依赖 SwiftUI / Foundation / NaturalLanguage / UniformTypeIdentifiers（均为系统框架）。
//  Swift 5.9 / iOS 17+；不使用任何 iOS 26 API，无需 #if compiler(>=6.2) 双保护。
//

import Foundation
import SwiftUI
import NaturalLanguage
import UniformTypeIdentifiers

// MARK: - 术语条目

struct TransWorkTermEntry: Identifiable, Codable, Hashable {
    let id: UUID
    var source: String
    var target: String

    init(id: UUID = UUID(), source: String, target: String) {
        self.id = id
        self.source = source
        self.target = target
    }
}

// MARK: - 目标语言

struct TransWorkLanguage: Identifiable, Hashable {
    let id: String
    let name: String

    static let all: [TransWorkLanguage] = [
        TransWorkLanguage(id: "en", name: "英语"),
        TransWorkLanguage(id: "zh-Hans", name: "简体中文"),
        TransWorkLanguage(id: "ja", name: "日语"),
        TransWorkLanguage(id: "ko", name: "韩语"),
        TransWorkLanguage(id: "fr", name: "法语"),
        TransWorkLanguage(id: "de", name: "德语"),
        TransWorkLanguage(id: "es", name: "西班牙语")
    ]

    static func displayName(for id: String) -> String {
        all.first { $0.id == id }?.name ?? id
    }
}

// MARK: - 记忆库条目（列表展示 / 复用）

struct TransWorkMemoryItem: Identifiable, Hashable {
    let id: String
    let source: String
    let targetID: String
    let translation: String
}

// MARK: - 检测 / 术语替换 / 默认译文

enum TransWorkEngine {
    /// 默认本地示例译文：无网络、无依赖也能完整编译与运行。
    static let demo: @Sendable (String, String) -> String = { source, targetID in
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return "【\(TransWorkLanguage.displayName(for: targetID))·示例译文】\(trimmed)"
    }

    /// 用 NaturalLanguage 做语言自动检测，返回归一后的语言 ID。
    static func detect(_ text: String) -> String? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage else { return nil }
        let raw = language.rawValue
        if TransWorkLanguage.all.contains(where: { $0.id == raw }) { return raw }
        if raw.hasPrefix("zh") { return "zh-Hans" }
        return raw
    }

    /// 术语表强制对照替换（按添加顺序依次替换）。
    static func applyingTerms(_ text: String, terms: [TransWorkTermEntry]) -> String {
        var result = text
        for term in terms where !term.source.isEmpty {
            result = result.replacingOccurrences(of: term.source, with: term.target)
        }
        return result
    }
}

// MARK: - 记忆库键

enum TransWorkMemoryKey {
    static func make(source: String, targetID: String) -> String {
        targetID + "|" + source.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 状态仓库

@MainActor
final class TransWorkStore: ObservableObject {
    @Published var sourceText: String = ""
    @Published var targetID: String = "en"
    @Published private(set) var detectedID: String?
    @Published private(set) var outputText: String = ""
    @Published private(set) var isTranslating: Bool = false
    @Published var terms: [TransWorkTermEntry] = []
    @Published private(set) var memory: [String: String] = [:]

    private let translate: @Sendable (String, String) async -> String
    private let defaults: UserDefaults
    private let memoryStorageKey = "TransWork.memory.v1"
    private let termsStorageKey = "TransWork.terms.v1"

    init(defaults: UserDefaults = .standard,
         translate: @escaping @Sendable (String, String) async -> String = { source, target in
             TransWorkEngine.demo(source, target)
         }) {
        self.defaults = defaults
        self.translate = translate
        load()
    }

    /// 记忆库列表（按原文排序）。
    var memoryItems: [TransWorkMemoryItem] {
        memory.map { key, value in
            let parts = key.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let lang = parts.first.map { String($0) } ?? "en"
            let src = parts.count > 1 ? String(parts[1]) : ""
            return TransWorkMemoryItem(id: key, source: src, targetID: lang, translation: value)
        }
        .sorted { $0.source < $1.source }
    }

    // MARK: 持久化

    private func load() {
        if let data = defaults.data(forKey: memoryStorageKey),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            memory = decoded
        }
        if let data = defaults.data(forKey: termsStorageKey),
           let decoded = try? JSONDecoder().decode([TransWorkTermEntry].self, from: data) {
            terms = decoded
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(memory) {
            defaults.set(data, forKey: memoryStorageKey)
        }
        if let data = try? JSONEncoder().encode(terms) {
            defaults.set(data, forKey: termsStorageKey)
        }
    }

    // MARK: 行为

    func updateDetection() {
        detectedID = TransWorkEngine.detect(sourceText)
    }

    func translateNow() async {
        let source = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, !isTranslating else { return }
        let key = TransWorkMemoryKey.make(source: source, targetID: targetID)
        if let cached = memory[key] {
            outputText = TransWorkEngine.applyingTerms(cached, terms: terms)
            return
        }
        isTranslating = true
        let raw = await translate(source, targetID)
        isTranslating = false
        memory[key] = raw
        persist()
        outputText = TransWorkEngine.applyingTerms(raw, terms: terms)
    }

    func addTerm(source: String, target: String) {
        let s = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !t.isEmpty else { return }
        terms.append(TransWorkTermEntry(source: s, target: t))
        persist()
        refreshOutput()
    }

    func deleteTerms(at offsets: IndexSet) {
        terms.remove(atOffsets: offsets)
        persist()
        refreshOutput()
    }

    func clearMemory() {
        memory.removeAll()
        persist()
    }

    func removeMemory(key: String) {
        memory.removeValue(forKey: key)
        persist()
    }

    func reuse(_ item: TransWorkMemoryItem) {
        sourceText = item.source
        targetID = item.targetID
        detectedID = TransWorkEngine.detect(item.source)
        outputText = TransWorkEngine.applyingTerms(item.translation, terms: terms)
    }

    private func refreshOutput() {
        guard !outputText.isEmpty else { return }
        let source = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = TransWorkMemoryKey.make(source: source, targetID: targetID)
        let raw = memory[key] ?? outputText
        outputText = TransWorkEngine.applyingTerms(raw, terms: terms)
    }
}

// MARK: - 导出文档（fileExporter 的 item 版本要求 Identifiable）

struct TransWorkExportDocument: FileDocument, Identifiable {
    let id = UUID()
    let text: String

    static var readableContentTypes: [UTType] { [.plainText] }

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents,
           let decoded = String(data: data, encoding: .utf8) {
            text = decoded
        } else {
            text = ""
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
