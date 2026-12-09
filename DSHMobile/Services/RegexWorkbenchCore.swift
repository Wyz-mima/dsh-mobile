import Foundation

// MARK: - 专业正则调试器 Core（模块前缀 RW，避免与工程内已有类型重名）

/// 正则匹配选项
struct RWRegexFlags: Codable, Equatable, Hashable {
    /// 忽略大小写
    var ignoreCase: Bool = false
    /// 多行模式：^ 与 $ 匹配每一行的首尾
    var multiline: Bool = false
    /// 点号匹配换行符
    var dotMatchesNewline: Bool = false

    /// 转换为 NSRegularExpression 的选项集合
    var nsOptions: NSRegularExpression.Options {
        var options: NSRegularExpression.Options = []
        if ignoreCase { options.insert(.caseInsensitive) }
        if multiline { options.insert(.anchorsMatchLines) }
        if dotMatchesNewline { options.insert(.dotMatchesLineSeparators) }
        return options
    }
}

/// 单个捕获组的信息
struct RWCaptureGroup: Identifiable, Hashable {
    var id: Int { index }
    /// 分组序号，从 1 开始（0 为整体匹配）
    let index: Int
    /// 捕获到的文本；未参与匹配时为空串
    let text: String
    /// 在 UTF-16 坐标系中的起始位置
    let location: Int
    /// 在 UTF-16 坐标系中的长度
    let length: Int

    /// 该分组是否实际参与了本次匹配
    var isParticipating: Bool {
        return location != NSNotFound
    }

    /// 便于展示的范围描述
    var rangeDescription: String {
        if !isParticipating { return "未参与匹配" }
        return "\(location) – \(location + length)"
    }
}

/// 单处匹配结果
struct RWMatchResult: Identifiable, Hashable {
    /// 匹配序号，从 0 开始
    let id: Int
    /// 整体匹配的文本
    let fullText: String
    /// 起始位置（UTF-16）
    let location: Int
    /// 长度（UTF-16）
    let length: Int
    /// 捕获组列表，不含整体匹配（序号 0）
    let captureGroups: [RWCaptureGroup]

    var rangeDescription: String {
        return "\(location) – \(location + length)"
    }
}

/// 高亮渲染用的文本片段
struct RWHighlightSegment: Identifiable, Hashable {
    let id: UUID
    let text: String
    let isMatch: Bool
    /// 对应的匹配序号；普通片段为 -1
    let matchIndex: Int

    init(text: String, isMatch: Bool, matchIndex: Int = -1, id: UUID = UUID()) {
        self.text = text
        self.isMatch = isMatch
        self.matchIndex = matchIndex
        self.id = id
    }
}

/// 正则编译状态
enum RWCompileState: Equatable {
    case idle
    case success
    case failure(String)
}

/// 模板分类
enum RWTemplateCategory: String, CaseIterable, Identifiable {
    case common = "常用"
    case network = "网络"
    case identity = "日期与身份"
    case text = "文本与数字"

    var id: String { return rawValue }
}

/// 常用正则模板
struct RWTemplate: Identifiable, Hashable {
    let id: String
    let name: String
    let pattern: String
    let sampleText: String
    let note: String
    let category: RWTemplateCategory

    init(id: String,
         name: String,
         pattern: String,
         sampleText: String,
         note: String,
         category: RWTemplateCategory) {
        self.id = id
        self.name = name
        self.pattern = pattern
        self.sampleText = sampleText
        self.note = note
        self.category = category
    }
}

/// 内置模板库
enum RWTemplateLibrary {
    static let all: [RWTemplate] = [
        RWTemplate(
            id: "email",
            name: "邮箱地址",
            pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
            sampleText: "联系邮箱：hello@example.com 或 dev.team@test.org.cn",
            note: "匹配常见邮箱格式，含多级域名",
            category: .common
        ),
        RWTemplate(
            id: "phone",
            name: "中国大陆手机号",
            pattern: #"1[3-9]\d{9}"#,
            sampleText: "手机号：13800138000、19912345678、12345（无效）",
            note: "11 位手机号，第二位为 3–9",
            category: .common
        ),
        RWTemplate(
            id: "url",
            name: "网址 URL",
            pattern: #"https?://[A-Za-z0-9.-]+(?:/[^\s]*)?"#,
            sampleText: "访问 https://www.example.com/path?q=1 或 http://test.org",
            note: "匹配 http / https 开头的链接",
            category: .network
        ),
        RWTemplate(
            id: "ipv4",
            name: "IPv4 地址",
            pattern: #"\b(?:\d{1,3}\.){3}\d{1,3}\b"#,
            sampleText: "网关 192.168.1.1，DNS 8.8.8.8，本地 127.0.0.1",
            note: "匹配点分十进制形式，不校验 0–255 范围",
            category: .network
        ),
        RWTemplate(
            id: "date",
            name: "日期 YYYY-MM-DD",
            pattern: #"\d{4}-\d{2}-\d{2}"#,
            sampleText: "日期：2026-12-09、2025-01-31、1999/12/31（斜杠不匹配）",
            note: "匹配短横线分隔的日期，不校验日期合法性",
            category: .identity
        ),
        RWTemplate(
            id: "idcard",
            name: "身份证号",
            pattern: #"\d{17}[\dXx]"#,
            sampleText: "身份证：110101199003072316 与 11010119900307231X",
            note: "18 位号码，末位可为数字或 X",
            category: .identity
        ),
        RWTemplate(
            id: "hexcolor",
            name: "十六进制颜色",
            pattern: #"#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})\b"#,
            sampleText: "颜色值：#fff、#1A2b3C、#12345（不匹配）",
            note: "匹配 3 位或 6 位十六进制颜色",
            category: .text
        ),
        RWTemplate(
            id: "chinese",
            name: "中文字符",
            pattern: #"[\u4e00-\u9fa5]+"#,
            sampleText: "中文段落 with English 混排文本",
            note: "匹配连续的常用汉字",
            category: .text
        ),
        RWTemplate(
            id: "integer",
            name: "整数",
            pattern: #"-?\d+"#,
            sampleText: "温度 -12℃，计数 42，编号 A100",
            note: "可带负号的整数",
            category: .text
        ),
        RWTemplate(
            id: "decimal",
            name: "小数",
            pattern: #"-?\d+\.\d+"#,
            sampleText: "价格 3.14、温度 -0.5、版本 1.0.2",
            note: "可带负号的十进制小数",
            category: .text
        )
    ]
}

/// 语法速查条目
struct RWSyntaxItem: Identifiable, Hashable {
    let id: String
    let token: String
    let meaning: String
    let example: String

    init(id: String, token: String, meaning: String, example: String) {
        self.id = id
        self.token = token
        self.meaning = meaning
        self.example = example
    }
}

/// 语法速查分组
struct RWSyntaxSection: Identifiable, Hashable {
    let id: String
    let title: String
    let items: [RWSyntaxItem]

    init(id: String, title: String, items: [RWSyntaxItem]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

/// 内置语法速查表
enum RWSyntaxReference {
    static let sections: [RWSyntaxSection] = [
        RWSyntaxSection(id: "char", title: "字符类", items: [
            RWSyntaxItem(id: "char-dot", token: #"."#, meaning: "匹配除换行外的任意字符（开启点匹配换行后包含换行）", example: "a.c"),
            RWSyntaxItem(id: "char-d", token: #"\d"#, meaning: "数字字符，等价于 [0-9]", example: #"\d{3}"#),
            RWSyntaxItem(id: "char-D", token: #"\D"#, meaning: "非数字字符", example: #"\D+"#),
            RWSyntaxItem(id: "char-w", token: #"\w"#, meaning: "单词字符：字母、数字或下划线", example: #"\w+"#),
            RWSyntaxItem(id: "char-W", token: #"\W"#, meaning: "非单词字符", example: #"\W+"#),
            RWSyntaxItem(id: "char-s", token: #"\s"#, meaning: "空白字符：空格、制表符、换行等", example: #"\s+"#),
            RWSyntaxItem(id: "char-S", token: #"\S"#, meaning: "非空白字符", example: #"\S+"#),
            RWSyntaxItem(id: "char-set", token: "[abc]", meaning: "字符集合，匹配其中任意一个字符", example: "[aeiou]"),
            RWSyntaxItem(id: "char-neg", token: "[^abc]", meaning: "排除型字符集合", example: "[^0-9]"),
            RWSyntaxItem(id: "char-range", token: "[a-z]", meaning: "字符范围", example: "[A-Za-z0-9]")
        ]),
        RWSyntaxSection(id: "quantifier", title: "量词", items: [
            RWSyntaxItem(id: "q-star", token: "*", meaning: "前一项出现 0 次或多次", example: "ab*c"),
            RWSyntaxItem(id: "q-plus", token: "+", meaning: "前一项出现 1 次或多次", example: "ab+c"),
            RWSyntaxItem(id: "q-quest", token: "?", meaning: "前一项出现 0 次或 1 次", example: "ab?c"),
            RWSyntaxItem(id: "q-n", token: #"{n}"#, meaning: "恰好出现 n 次", example: #"\d{4}"#),
            RWSyntaxItem(id: "q-nmore", token: #"{n,}"#, meaning: "至少出现 n 次", example: #"\d{2,}"#),
            RWSyntaxItem(id: "q-nm", token: #"{n,m}"#, meaning: "出现 n 到 m 次", example: #"\d{2,4}"#),
            RWSyntaxItem(id: "q-lazy", token: "*?", meaning: "懒惰量词，尽可能少地匹配", example: #"<.*?>"#)
        ]),
        RWSyntaxSection(id: "anchor", title: "锚点与边界", items: [
            RWSyntaxItem(id: "a-start", token: "^", meaning: "字符串开头；开启多行模式后匹配每行开头", example: #"^\d+"#),
            RWSyntaxItem(id: "a-end", token: "$", meaning: "字符串结尾；开启多行模式后匹配每行结尾", example: #"\d+$"#),
            RWSyntaxItem(id: "a-word", token: #"\b"#, meaning: "单词边界", example: #"\bcat\b"#),
            RWSyntaxItem(id: "a-nword", token: #"\B"#, meaning: "非单词边界", example: #"\Bcat"#)
        ]),
        RWSyntaxSection(id: "group", title: "分组与引用", items: [
            RWSyntaxItem(id: "g-capture", token: "(...)", meaning: "捕获组，内容可在捕获组列表中查看", example: #"(\d{4})-(\d{2})"#),
            RWSyntaxItem(id: "g-noncap", token: "(?:...)", meaning: "非捕获组，只分组不保存结果", example: #"(?:ab)+"#),
            RWSyntaxItem(id: "g-name", token: "(?<name>...)", meaning: "命名捕获组", example: #"(?<year>\d{4})"#),
            RWSyntaxItem(id: "g-back", token: #"\1"#, meaning: "反向引用第 1 个捕获组的内容", example: #"(\w+)\s+\1"#),
            RWSyntaxItem(id: "g-or", token: "|", meaning: "或：匹配左侧或右侧表达式", example: "cat|dog")
        ]),
        RWSyntaxSection(id: "escape", title: "转义字符", items: [
            RWSyntaxItem(id: "e-dot", token: #"\."#, meaning: "匹配字面的点号", example: #"a\.b"#),
            RWSyntaxItem(id: "e-newline", token: #"\n"#, meaning: "换行符", example: #"a\nb"#),
            RWSyntaxItem(id: "e-tab", token: #"\t"#, meaning: "制表符", example: #"a\tb"#),
            RWSyntaxItem(id: "e-slash", token: #"\\"#, meaning: "匹配字面的反斜杠", example: #"\\d"#)
        ])
    ]
}

/// 已保存的表达式条目
struct RWSavedExpression: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var pattern: String
    var sampleText: String
    var flags: RWRegexFlags
    var createdAt: Date

    init(name: String,
         pattern: String,
         sampleText: String,
         flags: RWRegexFlags,
         createdAt: Date = Date(),
         id: UUID = UUID()) {
        self.name = name
        self.pattern = pattern
        self.sampleText = sampleText
        self.flags = flags
        self.createdAt = createdAt
        self.id = id
    }
}

/// 正则相关错误（自定义 Error，便于统一转成中文提示）
enum RWRegexError: Error {
    case invalidPattern(String)
}

/// 中文文案工具
enum RWText {
    /// 从系统错误中提取可读描述
    static func errorDetail(from error: Error) -> String {
        let nsError = error as NSError
        if let detail = nsError.userInfo[NSLocalizedDescriptionKey] as? String, !detail.isEmpty {
            return detail
        }
        return nsError.localizedDescription
    }

    /// 将自定义错误转换为中文提示
    static func message(for error: RWRegexError) -> String {
        switch error {
        case .invalidPattern(let detail):
            return "正则编译失败：\(detail)"
        }
    }
}

// MARK: - 核心状态管理

final class RegexWorkbenchCore: ObservableObject {
    @Published var pattern: String = ""
    @Published var testText: String = ""
    @Published var flags: RWRegexFlags = RWRegexFlags()
    @Published private(set) var matches: [RWMatchResult] = []
    @Published private(set) var highlightedSegments: [RWHighlightSegment] = []
    @Published private(set) var compileState: RWCompileState = .idle
    @Published private(set) var savedExpressions: [RWSavedExpression] = []

    private enum StorageKey {
        static let pattern = "RWRegexWorkbench.pattern"
        static let testText = "RWRegexWorkbench.testText"
        static let flags = "RWRegexWorkbench.flags"
        static let saved = "RWRegexWorkbench.savedExpressions"
    }

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        loadDraft()
        loadSavedExpressions()
        rebuild()
    }

    // MARK: 实时匹配

    /// 依据当前表达式、测试文本与选项重新编译并计算全部结果
    func rebuild() {
        persistDraft()

        guard !pattern.isEmpty else {
            matches = []
            highlightedSegments = plainSegments()
            compileState = .idle
            return
        }

        do {
            let regex = try compiledRegex()
            let fullRange = NSRange(location: 0, length: testText.utf16.count)
            let results = regex.matches(in: testText, options: [], range: fullRange)

            var builtMatches: [RWMatchResult] = []
            var builtHighlights: [RWHighlightSegment] = []
            var cursor = testText.startIndex

            for (offset, result) in results.enumerated() {
                let groups = captureGroups(for: result)
                let matchedText = substring(in: result.range) ?? ""
                builtMatches.append(
                    RWMatchResult(
                        id: offset,
                        fullText: matchedText,
                        location: result.range.location,
                        length: result.range.length,
                        captureGroups: groups
                    )
                )

                guard let swiftRange = Range(result.range, in: testText),
                      swiftRange.lowerBound >= cursor else {
                    continue
                }
                if swiftRange.lowerBound > cursor {
                    builtHighlights.append(
                        RWHighlightSegment(
                            text: String(testText[cursor..<swiftRange.lowerBound]),
                            isMatch: false
                        )
                    )
                }
                builtHighlights.append(
                    RWHighlightSegment(
                        text: String(testText[swiftRange]),
                        isMatch: true,
                        matchIndex: offset
                    )
                )
                cursor = swiftRange.upperBound
            }

            if cursor < testText.endIndex {
                builtHighlights.append(
                    RWHighlightSegment(text: String(testText[cursor...]), isMatch: false)
                )
            }

            matches = builtMatches
            highlightedSegments = builtHighlights
            compileState = .success
        } catch let error as RWRegexError {
            matches = []
            highlightedSegments = plainSegments()
            compileState = .failure(RWText.message(for: error))
        } catch {
            matches = []
            highlightedSegments = plainSegments()
            compileState = .failure("正则编译失败：\(RWText.errorDetail(from: error))")
        }
    }

    /// 编译当前表达式；编译异常统一转成自定义错误
    private func compiledRegex() throws -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: flags.nsOptions)
        } catch {
            throw RWRegexError.invalidPattern(RWText.errorDetail(from: error))
        }
    }

    /// 将 NSRange（UTF-16）安全地转换为字符串片段
    private func substring(in range: NSRange) -> String? {
        guard let swiftRange = Range(range, in: testText) else { return nil }
        return String(testText[swiftRange])
    }

    /// 提取某处匹配的所有捕获组（跳过序号 0 的整体匹配）
    private func captureGroups(for result: NSTextCheckingResult) -> [RWCaptureGroup] {
        var groups: [RWCaptureGroup] = []
        let count = result.numberOfRanges
        guard count > 1 else { return groups }

        for index in 1..<count {
            let range = result.range(at: index)
            if range.location == NSNotFound {
                groups.append(
                    RWCaptureGroup(index: index, text: "", location: NSNotFound, length: 0)
                )
            } else {
                groups.append(
                    RWCaptureGroup(
                        index: index,
                        text: substring(in: range) ?? "",
                        location: range.location,
                        length: range.length
                    )
                )
            }
        }
        return groups
    }

    /// 出错或空表达式时，整段文本作为普通片段展示
    private func plainSegments() -> [RWHighlightSegment] {
        guard !testText.isEmpty else { return [] }
        return [RWHighlightSegment(text: testText, isMatch: false)]
    }

    // MARK: 模板与保存

    /// 应用模板：同时填入表达式与示例文本
    func applyTemplate(_ template: RWTemplate) {
        pattern = template.pattern
        testText = template.sampleText
        rebuild()
    }

    /// 仅填入模板表达式，保留当前测试文本
    func applyPatternOnly(_ template: RWTemplate) {
        pattern = template.pattern
        rebuild()
    }

    /// 保存当前表达式与测试文本
    func saveCurrentExpression(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "未命名表达式 \(savedExpressions.count + 1)" : trimmed
        let entry = RWSavedExpression(
            name: finalName,
            pattern: pattern,
            sampleText: testText,
            flags: flags
        )
        savedExpressions.insert(entry, at: 0)
        persistSavedExpressions()
    }

    func deleteSavedExpression(_ entry: RWSavedExpression) {
        savedExpressions.removeAll { $0.id == entry.id }
        persistSavedExpressions()
    }

    /// 载入已保存条目
    func applySavedExpression(_ entry: RWSavedExpression) {
        pattern = entry.pattern
        testText = entry.sampleText
        flags = entry.flags
        rebuild()
    }

    /// 清空输入与选项
    func resetAll() {
        pattern = ""
        testText = ""
        flags = RWRegexFlags()
        rebuild()
    }

    // MARK: 本地持久化

    private func loadDraft() {
        pattern = defaults.string(forKey: StorageKey.pattern) ?? ""
        testText = defaults.string(forKey: StorageKey.testText) ?? ""
        if let data = defaults.data(forKey: StorageKey.flags),
           let decoded = try? decoder.decode(RWRegexFlags.self, from: data) {
            flags = decoded
        }
    }

    private func loadSavedExpressions() {
        guard let data = defaults.data(forKey: StorageKey.saved),
              let decoded = try? decoder.decode([RWSavedExpression].self, from: data) else {
            return
        }
        savedExpressions = decoded.sorted { $0.createdAt > $1.createdAt }
    }

    private func persistDraft() {
        defaults.set(pattern, forKey: StorageKey.pattern)
        defaults.set(testText, forKey: StorageKey.testText)
        if let data = try? encoder.encode(flags) {
            defaults.set(data, forKey: StorageKey.flags)
        }
    }

    private func persistSavedExpressions() {
        if let data = try? encoder.encode(savedExpressions) {
            defaults.set(data, forKey: StorageKey.saved)
        }
    }
}
