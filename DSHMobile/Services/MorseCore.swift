import Foundation

// MARK: - 历史记录模型

enum MorseHistoryType: String, Codable {
    case encode = "编码"
    case decode = "解码"
}

struct MorseHistoryItem: Identifiable, Codable {
    let id: UUID
    let type: MorseHistoryType
    let input: String
    let output: String
    let date: Date

    init(id: UUID = UUID(),
         type: MorseHistoryType,
         input: String,
         output: String,
         date: Date = Date()) {
        self.id = id
        self.type = type
        self.input = input
        self.output = output
        self.date = date
    }
}

// MARK: - 节奏单元

/// 一个播放节拍：要么是信号（点/划），要么是静默间隔。
struct MorseBeat: Identifiable {
    let id: Int
    let isSignal: Bool
    let isDash: Bool
    let duration: TimeInterval
}

// MARK: - 核心逻辑

final class MorseCore {

    static let shared = MorseCore()
    private init() {}

    /// A-Z、0-9 与常见标点
    let morseMap: [Character: String] = [
        "A": ".-", "B": "-...", "C": "-.-.", "D": "-..", "E": ".",
        "F": "..-.", "G": "--.", "H": "....", "I": "..", "J": ".---",
        "K": "-.-", "L": ".-..", "M": "--", "N": "-.", "O": "---",
        "P": ".--.", "Q": "--.-", "R": ".-.", "S": "...", "T": "-",
        "U": "..-", "V": "...-", "W": ".--", "X": "-..-", "Y": "-.--",
        "Z": "--..",
        "0": "-----", "1": ".----", "2": "..---", "3": "...--",
        "4": "....-", "5": ".....", "6": "-....", "7": "--...",
        "8": "---..", "9": "----.",
        ".": ".-.-.-", ",": "--..--", "?": "..--..", "'": ".----.",
        "!": "-.-.--", "/": "-..-.", "(": "-.--.", ")": "-.--.-",
        "&": ".-...", ":": "---...", ";": "-.-.-.", "=": "-...-",
        "+": ".-.-.", "-": "-....-", "_": "..--.-", "\"": ".-..-.",
        "$": "...-..-", "@": ".--.-."
    ]

    lazy var reverseMap: [String: Character] = {
        var result: [String: Character] = [:]
        for (char, code) in morseMap { result[code] = char }
        return result
    }()

    // MARK: 编码

    /// 文本 → 摩斯码：字母间空格，单词间 " / "。
    func encode(_ text: String) -> String {
        var words: [String] = []
        for rawWord in text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }) {
            var codes: [String] = []
            for ch in String(rawWord).uppercased() {
                if let code = morseMap[ch] {
                    codes.append(code)
                }
            }
            if !codes.isEmpty {
                words.append(codes.joined(separator: " "))
            }
        }
        return words.joined(separator: " / ")
    }

    // MARK: 解码

    /// 摩斯码 → 文本；未知码以 "?" 表示。
    func decode(_ morse: String) -> String {
        let tokens = morse.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" })
        var result = ""
        for token in tokens {
            let t = String(token)
            if t == "/" {
                if !result.isEmpty && !result.hasSuffix(" ") {
                    result += " "
                }
                continue
            }
            if let ch = reverseMap[t] {
                result.append(ch)
            } else if !t.isEmpty {
                result += "?"
            }
        }
        return result
    }

    // MARK: 节奏生成

    /// 依据标准 PARIS 计时：点 1 单位、划 3 单位、字符间隔 3 单位、单词间隔 7 单位。
    /// 单位时长 = 1200 / WPM 毫秒。
    func beats(for morse: String, wpm: Int) -> [MorseBeat] {
        let unit = 1.2 / Double(max(1, wpm))
        var result: [MorseBeat] = []
        var index = 0

        let components = morse.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" })

        for (ci, comp) in components.enumerated() {
            let token = String(comp)
            if token == "/" {
                result.append(MorseBeat(id: index, isSignal: false, isDash: false, duration: unit * 7))
                index += 1
                continue
            }

            let symbols = Array(token)
            for (si, symbol) in symbols.enumerated() {
                let isDash = symbol == "-"
                result.append(MorseBeat(
                    id: index,
                    isSignal: true,
                    isDash: isDash,
                    duration: unit * (isDash ? 3 : 1)
                ))
                index += 1
                if si < symbols.count - 1 {
                    result.append(MorseBeat(id: index, isSignal: false, isDash: false, duration: unit))
                    index += 1
                }
            }

            let nextIsWordBreak = ci + 1 < components.count && String(components[ci + 1]) == "/"
            if !nextIsWordBreak {
                result.append(MorseBeat(id: index, isSignal: false, isDash: false, duration: unit * 3))
                index += 1
            }
        }
        return result
    }

    // MARK: 历史记录（UserDefaults + Codable）

    private let historyKey = "MorseCodeKit.history.v1"
    private let maxHistoryCount = 50

    func loadHistory() -> [MorseHistoryItem] {
        guard let data = UserDefaults.standard.data(forKey: historyKey) else { return [] }
        do {
            return try JSONDecoder().decode([MorseHistoryItem].self, from: data)
        } catch {
            return []
        }
    }

    func saveHistory(_ items: [MorseHistoryItem]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: historyKey)
    }

    @discardableResult
    func addHistory(type: MorseHistoryType, input: String, output: String) -> [MorseHistoryItem] {
        var items = loadHistory()
        items.insert(MorseHistoryItem(type: type, input: input, output: output), at: 0)
        if items.count > maxHistoryCount {
            items = Array(items.prefix(maxHistoryCount))
        }
        saveHistory(items)
        return items
    }

    func clearHistory() {
        UserDefaults.standard.removeObject(forKey: historyKey)
    }
}
