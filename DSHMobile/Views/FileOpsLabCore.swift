import Foundation

// 全部符号带 FileOpsLab 前缀，防止顶层冲突
struct FileOpsLabRecord: Identifiable, Codable {
    var id: String
    var fileName: String
    var content: String
    var sourcePath: String
    var importedAt: Date
    var isBinaryPlaceholder: Bool

    init(id: String = UUID().uuidString, fileName: String, content: String,
         sourcePath: String, importedAt: Date = Date(), isBinaryPlaceholder: Bool = false) {
        self.id = id
        self.fileName = fileName
        self.content = content
        self.sourcePath = sourcePath
        self.importedAt = importedAt
        self.isBinaryPlaceholder = isBinaryPlaceholder
    }
}

struct FileOpsLabHistoryEntry: Identifiable, Codable {
    var id: String
    var at: Date
    var operationRaw: String
    var detail: String

    init(id: String = UUID().uuidString, at: Date = Date(), operationRaw: String, detail: String) {
        self.id = id
        self.at = at
        self.operationRaw = operationRaw
        self.detail = detail
    }
}

// 用 struct 而非 tuple，便于 ForEach 直接使用
struct FileOpsLabRenamePair: Identifiable {
    var id: String { old }
    var old: String
    var new: String
}

struct FileOpsLabStats {
    var characters: Int
    var words: Int
    var lines: Int
    var bytes: Int
}

enum FileOpsLabOperation: String, Codable, CaseIterable {
    case importFile, manualAdd, rename, convert, share, delete, clear

    var title: String {
        switch self {
        case .importFile: return "导入文件"
        case .manualAdd:  return "手动添加"
        case .rename:     return "批量重命名"
        case .convert:    return "格式转换"
        case .share:      return "分享导出"
        case .delete:     return "删除记录"
        case .clear:      return "清空"
        }
    }

    var symbol: String {
        switch self {
        case .importFile: return "folder.badge.plus"
        case .manualAdd:  return "square.and.pencil"
        case .rename:     return "pencil"
        case .convert:    return "arrow.left.arrow.right"
        case .share:      return "square.and.arrow.up"
        case .delete:     return "trash"
        case .clear:      return "trash.circle"
        }
    }
}

enum FileOpsLabConversion: String, Codable, CaseIterable, Identifiable {
    case none, toBase64, fromBase64, uppercase, lowercase

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none:       return "原文"
        case .toBase64:   return "转 Base64"
        case .fromBase64: return "解 Base64"
        case .uppercase:  return "大写"
        case .lowercase:  return "小写"
        }
    }
}

// MARK: - Core：纯 Foundation 逻辑 + UserDefaults 持久化 + 零网络
final class FileOpsLabCore: ObservableObject {

    private struct FileOpsLabStored: Codable {
        var records: [FileOpsLabRecord]
        var history: [FileOpsLabHistoryEntry]
        var renamePrefix: String
        var renameStartIndex: Int
        var conversionRaw: String
    }

    @Published var records: [FileOpsLabRecord] = []
    @Published var history: [FileOpsLabHistoryEntry] = []
    @Published var selectedRecordID: String?
    @Published var renamePrefix: String = "文件"
    @Published var renameStartIndex: Int = 1
    @Published var conversion: FileOpsLabConversion = .none
    @Published var lastError: String?

    private let storeKey = "FileOpsLabCore.state.v1"

    var selectedRecord: FileOpsLabRecord? {
        if let id = selectedRecordID, let found = records.first(where: { $0.id == id }) { return found }
        return records.first
    }

    var renamePreviewPairs: [FileOpsLabRenamePair] {
        let base = renamePrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        return records.enumerated().map { index, record in
            let numberText = String(format: "%03d", renameStartIndex + index)
            let newName = base.isEmpty ? "文件_\(numberText)" : "\(base)_\(numberText)"
            return FileOpsLabRenamePair(old: record.fileName, new: newName)
        }
    }

    init() { load() }

    func setSelected(_ id: String) { selectedRecordID = id }
    func reportError(_ message: String) { lastError = message }
    func clearError() { lastError = nil }

    // 从安全作用域 URL 读取（文件类能力由 View 层 #if canImport 保护）
    func importFileURL(_ url: URL) {
        guard url.isFileURL else { reportError("仅支持本地文件 URL。"); return }
        let didStart = url.startAccessingSecurityScopedResource()
        defer { if didStart { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let name = url.lastPathComponent
            if let text = String(data: data, encoding: .utf8) {
                addRecord(text: text, name: name, source: url.path, binary: false)
            } else {
                // 二进制文件降级：只登记元信息，不写入乱码
                let placeholder = "[二进制文件：\(name)，\(data.count) 字节；文本转换与统计不可用]"
                addRecord(text: placeholder, name: name, source: url.path, binary: true)
            }
        } catch {
            reportError("读取文件失败：\(error.localizedDescription)")
        }
    }

    // fileImporter 不可用时的零权限降级路径
    func addManualText(_ text: String, name: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        addRecord(text: text, name: name, source: "手动输入", binary: false)
        addHistory(.manualAdd, detail: "手动添加「\(name)」")
        save()
    }

    private func addRecord(text: String, name: String, source: String, binary: Bool) {
        let record = FileOpsLabRecord(
            fileName: name.isEmpty ? "未命名.txt" : name,
            content: text, sourcePath: source, isBinaryPlaceholder: binary
        )
        var next = records
        next.insert(record, at: 0)
        records = next
        selectedRecordID = record.id
        if !binary { addHistory(.importFile, detail: "导入「\(record.fileName)」") }
        save()
    }

    func applyBatchRename() {
        let base = renamePrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated: [FileOpsLabRecord] = []
        for (index, record) in records.enumerated() {
            var item = record
            let numberText = String(format: "%03d", renameStartIndex + index)
            item.fileName = base.isEmpty ? "文件_\(numberText)" : "\(base)_\(numberText)"
            updated.append(item)
        }
        records = updated
        addHistory(.rename, detail: "批量重命名 \(updated.count) 项，前缀「\(renamePrefix)」")
        save()
    }

    func convertedText(for record: FileOpsLabRecord) -> String {
        guard !record.isBinaryPlaceholder else { return "二进制文件不支持文本转换。" }
        switch conversion {
        case .none:     return record.content
        case .toBase64: return Data(record.content.utf8).base64EncodedString()
        case .fromBase64:
            let clean = record.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let data = Data(base64Encoded: clean),
                  let decoded = String(data: data, encoding: .utf8) else {
                return "⚠️ Base64 解码失败：内容不是合法的 Base64 文本。"
            }
            return decoded
        case .uppercase: return record.content.uppercased()
        case .lowercase: return record.content.lowercased()
        }
    }

    func stats(for record: FileOpsLabRecord) -> FileOpsLabStats {
        let text = record.content
        return FileOpsLabStats(
            characters: text.count,
            words: text.split(whereSeparator: \.isWhitespace).count,
            lines: text.isEmpty ? 0 : text.split(whereSeparator: \.isNewline).count,
            bytes: text.utf8.count
        )
    }

    func applyConversionAsCopy() {
        guard let source = selectedRecord, !source.isBinaryPlaceholder else {
            reportError("请先选择一份文本文件。")
            return
        }
        let suffix: String
        switch conversion {
        case .toBase64:   suffix = "_base64"
        case .fromBase64: suffix = "_decoded"
        case .uppercase:  suffix = "_upper"
        case .lowercase:  suffix = "_lower"
        case .none:       suffix = "_copy"
        }
        let copy = FileOpsLabRecord(
            fileName: source.fileName + suffix + ".txt",
            content: convertedText(for: source),
            sourcePath: "由「\(source.fileName)」转换"
        )
        var next = records
        next.insert(copy, at: 0)
        records = next
        selectedRecordID = copy.id
        addHistory(.convert, detail: "「\(source.fileName)」→ \(conversion.title) → 新副本")
        save()
    }

    func recordShare(_ fileName: String) {
        addHistory(.share, detail: "分享导出「\(fileName)」"); save()
    }

    func deleteRecord(_ id: String) {
        guard let target = records.first(where: { $0.id == id }) else { return }
        var next = records
        next.removeAll { $0.id == id }
        records = next
        if selectedRecordID == id { selectedRecordID = next.first?.id }
        addHistory(.delete, detail: "删除「\(target.fileName)」")
        save()
    }

    func clearAll() {
        addHistory(.clear, detail: "清空全部 \(records.count) 条记录")
        records = []
        selectedRecordID = nil
        save()
    }

    func clearHistory() { history = []; save() }

    private func addHistory(_ operation: FileOpsLabOperation, detail: String) {
        let entry = FileOpsLabHistoryEntry(operationRaw: operation.rawValue, detail: detail)
        var next = history
        next.insert(entry, at: 0)
        if next.count > 60 { next = Array(next.prefix(60)) }
        history = next
    }

    func save() {
        let stored = FileOpsLabStored(
            records: records, history: history, renamePrefix: renamePrefix,
            renameStartIndex: renameStartIndex, conversionRaw: conversion.rawValue
        )
        guard let encoded = try? JSONEncoder().encode(stored) else { return }
        UserDefaults.standard.set(encoded, forKey: storeKey)
    }

    // 先解到局部常量再赋值，规避 self-capture 顺序问题
    private func load() {
        guard let blob = UserDefaults.standard.data(forKey: storeKey),
              let decoded = try? JSONDecoder().decode(FileOpsLabStored.self, from: blob) else {
            seedSamples()
            return
        }
        let nextRecords = decoded.records
        records = nextRecords; history = decoded.history
        renamePrefix = decoded.renamePrefix
        renameStartIndex = decoded.renameStartIndex
        conversion = FileOpsLabConversion(rawValue: decoded.conversionRaw) ?? .none
        selectedRecordID = nextRecords.first?.id
    }

    // 首次启动示例数据，保证界面不空白
    private func seedSamples() {
        let welcome = FileOpsLabRecord(
            fileName: "welcome.txt",
            content: "欢迎使用文件快速操作台！\n导入或手动添加文本后，可批量重命名、转换 Base64、查看统计并分享导出。\n所有操作均在本地完成，无需联网。",
            sourcePath: "内置示例"
        )
        let notes = FileOpsLabRecord(
            fileName: "notes.txt",
            content: "Hello DSHMobile.\nThis is a sample note for text statistics and Base64 conversion demo.",
            sourcePath: "内置示例"
        )
        records = [welcome, notes]
        history = [FileOpsLabHistoryEntry(
            operationRaw: FileOpsLabOperation.importFile.rawValue,
            detail: "载入 2 条示例记录"
        )]
        selectedRecordID = welcome.id
        save()
    }
}
