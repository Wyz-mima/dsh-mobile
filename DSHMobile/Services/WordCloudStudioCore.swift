import Foundation
import NaturalLanguage

// MARK: - 配色方案

/// 词云配色方案：以整数原始值存储，便于 UserDefaults 编解码。
enum WordCloudColorScheme: Int, Codable, CaseIterable, Identifiable, Hashable {
    case warm = 0
    case cool = 1
    case rainbow = 2
    case monochrome = 3

    var id: Int { return rawValue }

    /// 中文名称。
    var displayName: String {
        switch self {
        case .warm: return "暖色"
        case .cool: return "冷色"
        case .rainbow: return "彩虹"
        case .monochrome: return "单色"
        }
    }

    /// 该方案下的调色板（十六进制颜色字符串）。
    var palette: [String] {
        switch self {
        case .warm:
            return ["#E74C3C", "#E67E22", "#F1C40F", "#C0392B", "#D35400", "#F39C12"]
        case .cool:
            return ["#3498DB", "#2980B9", "#1ABC9C", "#16A085", "#8E44AD", "#2E86C1"]
        case .rainbow:
            return ["#E74C3C", "#E67E22", "#F1C40F", "#2ECC71", "#3498DB", "#9B59B6", "#E91E63", "#00BCD4"]
        case .monochrome:
            return ["#2C3E50", "#34495E", "#4A6274", "#5D7A8C", "#7F96A3", "#A9B7C0"]
        }
    }
}

// MARK: - 布局画布尺寸

/// 词云逻辑画布尺寸（视图层按宽度等比缩放显示）。
enum WordCloudLayoutMetrics {
    static let canvasWidth: CGFloat = 600
    static let canvasHeight: CGFloat = 400
}

// MARK: - 数据模型

/// 单个词条及其出现次数。
struct WordFrequency: Identifiable, Codable, Equatable {
    var id: String { return word }
    var word: String
    var count: Int
}

/// 一个已经完成布局的词（含位置、字号与颜色）。
struct WordCloudWord: Identifiable, Equatable {
    var id: String { return word }
    var word: String
    var count: Int
    var fontSize: CGFloat
    var colorHex: String
    /// 逻辑画布中的中心点 X。
    var x: CGFloat
    /// 逻辑画布中的中心点 Y。
    var y: CGFloat
}

/// 可持久化的词云配置。
struct WordCloudConfig: Codable {
    var maxWords: Int = 60
    var minFontSize: CGFloat = 12
    var maxFontSize: CGFloat = 44
    var colorScheme: WordCloudColorScheme = .warm
    var showFrequency: Bool = true
}

/// 写入 UserDefaults 的完整数据（仅保存配置，不保存输入原文，避免敏感文本落盘）。
struct WordCloudStore: Codable {
    var config: WordCloudConfig = WordCloudConfig()
}

// MARK: - 状态管理

/// 词云生成器核心：分词、词频统计、确定性螺旋布局、SVG 导出与本地配置持久化。
class WordCloudStudioCore: ObservableObject {
    /// 用户输入的原始文本（不落盘）。
    @Published var inputText: String = ""
    /// 解析后的词频列表（按次数降序）。
    @Published private(set) var words: [WordFrequency] = []
    /// 完成布局的词云词语。
    @Published private(set) var layout: [WordCloudWord] = []
    /// 当前配置（只读对外，通过专用方法修改并持久化）。
    @Published private(set) var config: WordCloudConfig = WordCloudConfig()

    private let storageKey = "WordCloudStudio.Store.v1"

    /// 常见中英文停用词，统计时过滤。
    private static let stopWords: Set<String> = [
        "的", "了", "和", "是", "在", "我们", "你们", "他们", "这", "那", "有", "也", "就",
        "都", "而", "及", "与", "或", "一个", "没有", "不是", "可以", "作者", "这个", "那个",
        "the", "and", "for", "with", "that", "this", "from", "are", "was", "were", "have",
        "has", "had", "but", "not", "you", "your", "our", "their", "its", "into", "about",
        "than", "then", "when", "what", "which", "who", "will", "would", "can", "could",
        "should", "there", "here", "they", "them", "his", "her", "she", "him", "all", "any"
    ]

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(WordCloudStore.self, from: data) {
            self.config = decoded.config
        }
    }

    // MARK: 本地持久化

    /// 将当前配置写入 UserDefaults。
    func save() {
        let store = WordCloudStore(config: config)
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // MARK: 分词与统计

    /// 判断词条是否含有字母、数字或汉字等有意义字符。
    private func isMeaningful(_ token: String) -> Bool {
        for scalar in token.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                return true
            }
        }
        return false
    }

    /// 使用 NLTokenizer 进行中英文分词，并过滤停用词与噪声。
    private func tokenize(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        var result: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let raw = String(text[range])
            let normalized = raw.lowercased()
            if normalized.count >= 2, isMeaningful(normalized), !Self.stopWords.contains(normalized) {
                result.append(normalized)
            }
            return true
        }
        return result
    }

    /// 重新分析输入文本：分词 -> 过滤 -> 词频统计 -> 重新布局。
    func analyze() {
        let tokens = tokenize(inputText)
        var counts: [String: Int] = [:]
        for token in tokens {
            counts[token, default: 0] += 1
        }
        let sorted = counts.map { WordFrequency(word: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count == rhs.count {
                    return lhs.word < rhs.word
                }
                return lhs.count > rhs.count
            }
        words = sorted
        regenerateLayout()
    }

    // MARK: 布局算法

    /// 估算文字宽度：西文按较窄字宽估算，中文按接近字号的字宽估算。
    private func estimateWidth(of word: String, fontSize: CGFloat) -> CGFloat {
        var width: CGFloat = 0
        for ch in word {
            if ch.isASCII {
                width += fontSize * 0.58
            } else {
                width += fontSize * 1.0
            }
        }
        return max(width, fontSize)
    }

    /// 按索引与配色方案确定颜色（确定性，不依赖随机数）。
    private func colorFor(index: Int, scheme: WordCloudColorScheme) -> String {
        let palette = scheme.palette
        guard !palette.isEmpty else { return "#333333" }
        return palette[index % palette.count]
    }

    /// 确定性阿基米德螺旋布局：从画布中心向外扫描，遇到可用空位即放置。
    private func regenerateLayout() {
        let selected = Array(words.prefix(max(1, config.maxWords)))
        guard !selected.isEmpty else {
            layout = []
            return
        }

        let maxCount = selected.first?.count ?? 1
        let minCount = selected.last?.count ?? 1
        let span = max(1, maxCount - minCount)

        var placedRects: [CGRect] = []
        var result: [WordCloudWord] = []
        let centerX = Double(WordCloudLayoutMetrics.canvasWidth) / 2.0
        let centerY = Double(WordCloudLayoutMetrics.canvasHeight) / 2.0

        for (index, item) in selected.enumerated() {
            let ratio = Double(item.count - minCount) / Double(span)
            let fontSize = config.minFontSize + CGFloat(ratio) * CGFloat(config.maxFontSize - config.minFontSize)
            let boxWidth = Double(estimateWidth(of: item.word, fontSize: fontSize)) + 10.0
            let boxHeight = Double(fontSize) + 8.0

            var best: CGPoint? = nil
            var t = 0.0
            while t < 800 {
                let angle = t * 0.32
                let radius = 2.6 * t
                let px = centerX + radius * cos(angle)
                let py = centerY + radius * sin(angle) * 0.62
                let rect = CGRect(x: CGFloat(px - boxWidth / 2.0),
                                  y: CGFloat(py - boxHeight / 2.0),
                                  width: CGFloat(boxWidth),
                                  height: CGFloat(boxHeight))
                let inside = rect.minX >= 2
                    && rect.maxX <= WordCloudLayoutMetrics.canvasWidth - 2
                    && rect.minY >= 2
                    && rect.maxY <= WordCloudLayoutMetrics.canvasHeight - 2
                if inside {
                    var collides = false
                    for existing in placedRects {
                        if rect.intersects(existing) {
                            collides = true
                            break
                        }
                    }
                    if !collides {
                        best = CGPoint(x: CGFloat(px), y: CGFloat(py))
                        placedRects.append(rect)
                        break
                    }
                }
                t += 1
            }

            if let position = best {
                result.append(WordCloudWord(word: item.word,
                                            count: item.count,
                                            fontSize: fontSize,
                                            colorHex: colorFor(index: index, scheme: config.colorScheme),
                                            x: position.x,
                                            y: position.y))
            }
        }
        layout = result
    }

    // MARK: 配置更新

    /// 更新最多显示词数。
    func updateMaxWords(_ value: Int) {
        config.maxWords = max(5, min(200, value))
        regenerateLayout()
        save()
    }

    /// 更新最小字号。
    func updateMinFontSize(_ value: CGFloat) {
        config.minFontSize = max(8, min(value, config.maxFontSize - 4))
        regenerateLayout()
        save()
    }

    /// 更新最大字号。
    func updateMaxFontSize(_ value: CGFloat) {
        config.maxFontSize = max(config.minFontSize + 4, min(value, 72))
        regenerateLayout()
        save()
    }

    /// 更新配色方案。
    func updateColorScheme(_ scheme: WordCloudColorScheme) {
        config.colorScheme = scheme
        regenerateLayout()
        save()
    }

    /// 更新词云中是否显示词频数字。
    func updateShowFrequency(_ value: Bool) {
        config.showFrequency = value
        save()
    }

    /// 清空输入与结果（不影响已保存配置）。
    func clearAll() {
        inputText = ""
        words = []
        layout = []
    }

    // MARK: SVG 导出

    /// 转义 XML 特殊字符，避免词条内容破坏 SVG 结构。
    private func escapeXML(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: "&", with: "&amp;")
        result = result.replacingOccurrences(of: "<", with: "&lt;")
        result = result.replacingOccurrences(of: ">", with: "&gt;")
        result = result.replacingOccurrences(of: "\"", with: "&quot;")
        result = result.replacingOccurrences(of: "'", with: "&apos;")
        return result
    }

    /// 将 CGFloat 格式化为一位小数字符串。
    private func formatNumber(_ value: CGFloat) -> String {
        return String(format: "%.1f", Double(value))
    }

    /// 把当前布局导出为 SVG 文本：序列化每个 Text 的坐标、字号与颜色。
    func exportSVG() -> String {
        let width = Int(WordCloudLayoutMetrics.canvasWidth)
        let height = Int(WordCloudLayoutMetrics.canvasHeight)
        var lines: [String] = []
        lines.append("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"\(height)\" viewBox=\"0 0 \(width) \(height)\">")
        lines.append("  <rect width=\"100%\" height=\"100%\" fill=\"#FFFFFF\"/>")
        for item in layout {
            let escaped = escapeXML(item.word)
            let x = formatNumber(item.x)
            let y = formatNumber(item.y)
            let size = formatNumber(item.fontSize)
            lines.append("  <text x=\"\(x)\" y=\"\(y)\" font-size=\"\(size)\" fill=\"\(item.colorHex)\" text-anchor=\"middle\" dominant-baseline=\"middle\" font-family=\"-apple-system, Helvetica, Arial, sans-serif\">\(escaped)</text>")
        }
        lines.append("</svg>")
        return lines.joined(separator: "\n")
    }
}
