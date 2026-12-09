import Foundation
import SwiftUI
import Combine

// MARK: - 表达式求值错误

enum MathStudioError: Error {
    case invalidCharacter(Character)
    case syntaxError
    case divisionByZero
    case unknownVariable(String)
    case unknownFunction(String)
    case mathError(String)
}

// MARK: - 词法分析

enum MathStudioToken {
    case number(Double)
    case identifier(String)
    case plus
    case minus
    case multiply
    case divide
    case power
    case leftParen
    case rightParen
    case invalid(Character)
    case end
}

struct MathStudioTokenizer {
    private let characters: [Character]
    private var position: Int = 0

    init(_ input: String) {
        self.characters = Array(input)
    }

    mutating func nextToken() -> MathStudioToken {
        while position < characters.count && characters[position].isWhitespace {
            position += 1
        }
        guard position < characters.count else {
            return .end
        }
        let current = characters[position]
        if current.isNumber || current == "." {
            var text = ""
            while position < characters.count {
                let c = characters[position]
                if c.isNumber || c == "." {
                    text.append(c)
                    position += 1
                } else {
                    break
                }
            }
            return .number(Double(text) ?? 0)
        }
        if current.isLetter {
            var text = ""
            while position < characters.count {
                let c = characters[position]
                if c.isLetter || c.isNumber || c == "_" {
                    text.append(c)
                    position += 1
                } else {
                    break
                }
            }
            return .identifier(text.lowercased())
        }
        position += 1
        switch current {
        case "+": return .plus
        case "-": return .minus
        case "*": return .multiply
        case "/": return .divide
        case "^": return .power
        case "(": return .leftParen
        case ")": return .rightParen
        default: return .invalid(current)
        }
    }
}

// MARK: - 递归下降解析器
// 语法：
// expression := term (('+' | '-') term)*
// term       := unary (('*' | '/') unary)*
// unary      := ('+' | '-') unary | power
// power      := primary ('^' unary)?     （右结合）
// primary    := number | identifier | identifier '(' expression ')' | '(' expression ')'

struct MathStudioParser {
    private var tokenizer: MathStudioTokenizer
    private var current: MathStudioToken
    private let ans: Double

    init(input: String, ans: Double) {
        self.tokenizer = MathStudioTokenizer(input)
        self.current = .end
        self.ans = ans
        self.current = tokenizer.nextToken()
    }

    mutating func parse() throws -> Double {
        let value = try parseExpression()
        if case .end = current {
            return value
        }
        throw MathStudioError.syntaxError
    }

    private mutating func advance() {
        current = tokenizer.nextToken()
    }

    private mutating func parseExpression() throws -> Double {
        var value = try parseTerm()
        while true {
            switch current {
            case .plus:
                advance()
                let right = try parseTerm()
                value += right
            case .minus:
                advance()
                let right = try parseTerm()
                value -= right
            default:
                return value
            }
        }
    }

    private mutating func parseTerm() throws -> Double {
        var value = try parseUnary()
        while true {
            switch current {
            case .multiply:
                advance()
                let right = try parseUnary()
                value *= right
            case .divide:
                advance()
                let right = try parseUnary()
                if right == 0 {
                    throw MathStudioError.divisionByZero
                }
                value /= right
            default:
                return value
            }
        }
    }

    private mutating func parseUnary() throws -> Double {
        switch current {
        case .minus:
            advance()
            let value = try parseUnary()
            return -value
        case .plus:
            advance()
            return try parseUnary()
        default:
            return try parsePower()
        }
    }

    private mutating func parsePower() throws -> Double {
        let base = try parsePrimary()
        if case .power = current {
            advance()
            let exponent = try parseUnary()
            return pow(base, exponent)
        }
        return base
    }

    private mutating func parsePrimary() throws -> Double {
        switch current {
        case .number(let value):
            advance()
            return value
        case .leftParen:
            advance()
            let value = try parseExpression()
            guard case .rightParen = current else {
                throw MathStudioError.syntaxError
            }
            advance()
            return value
        case .identifier(let name):
            advance()
            if case .leftParen = current {
                advance()
                let argument = try parseExpression()
                guard case .rightParen = current else {
                    throw MathStudioError.syntaxError
                }
                advance()
                return try MathStudioParser.applyFunction(name, argument)
            }
            if name == "ans" {
                return ans
            }
            throw MathStudioError.unknownVariable(name)
        case .invalid(let character):
            throw MathStudioError.invalidCharacter(character)
        default:
            throw MathStudioError.syntaxError
        }
    }

    private static func applyFunction(_ name: String, _ x: Double) throws -> Double {
        switch name {
        case "sin":
            return sin(x)
        case "cos":
            return cos(x)
        case "tan":
            return tan(x)
        case "sqrt":
            guard x >= 0 else { throw MathStudioError.mathError("平方根不能为负数") }
            return sqrt(x)
        case "log":
            guard x > 0 else { throw MathStudioError.mathError("对数必须为正数") }
            return log10(x)
        case "ln":
            guard x > 0 else { throw MathStudioError.mathError("对数必须为正数") }
            return log(x)
        case "abs":
            return abs(x)
        default:
            throw MathStudioError.unknownFunction(name)
        }
    }
}

// MARK: - 单位换算

enum MathStudioUnitCategory: String, CaseIterable, Identifiable {
    case length = "长度"
    case weight = "重量"
    case temperature = "温度"
    case time = "时间"
    case data = "数据量"
    case area = "面积"

    var id: String { rawValue }
}

/// 单位定义：基准值 = 原值 * factor + offset；目标值 = (基准值 - offset) / factor
struct MathStudioUnit: Identifiable, Hashable {
    let id: String
    let name: String
    let symbol: String
    let factor: Double
    let offset: Double

    static func units(for category: MathStudioUnitCategory) -> [MathStudioUnit] {
        switch category {
        case .length:
            return [
                MathStudioUnit(id: "length-mm", name: "毫米", symbol: "mm", factor: 0.001, offset: 0),
                MathStudioUnit(id: "length-cm", name: "厘米", symbol: "cm", factor: 0.01, offset: 0),
                MathStudioUnit(id: "length-m", name: "米", symbol: "m", factor: 1, offset: 0),
                MathStudioUnit(id: "length-km", name: "千米", symbol: "km", factor: 1000, offset: 0),
                MathStudioUnit(id: "length-in", name: "英寸", symbol: "in", factor: 0.0254, offset: 0),
                MathStudioUnit(id: "length-ft", name: "英尺", symbol: "ft", factor: 0.3048, offset: 0),
                MathStudioUnit(id: "length-yd", name: "码", symbol: "yd", factor: 0.9144, offset: 0),
                MathStudioUnit(id: "length-mi", name: "英里", symbol: "mi", factor: 1609.344, offset: 0)
            ]
        case .weight:
            return [
                MathStudioUnit(id: "weight-mg", name: "毫克", symbol: "mg", factor: 0.000001, offset: 0),
                MathStudioUnit(id: "weight-g", name: "克", symbol: "g", factor: 0.001, offset: 0),
                MathStudioUnit(id: "weight-kg", name: "千克", symbol: "kg", factor: 1, offset: 0),
                MathStudioUnit(id: "weight-t", name: "吨", symbol: "t", factor: 1000, offset: 0),
                MathStudioUnit(id: "weight-oz", name: "盎司", symbol: "oz", factor: 0.028349523125, offset: 0),
                MathStudioUnit(id: "weight-lb", name: "磅", symbol: "lb", factor: 0.45359237, offset: 0)
            ]
        case .temperature:
            return [
                MathStudioUnit(id: "temp-c", name: "摄氏度", symbol: "°C", factor: 1, offset: 0),
                MathStudioUnit(id: "temp-f", name: "华氏度", symbol: "°F", factor: 5.0 / 9.0, offset: -160.0 / 9.0),
                MathStudioUnit(id: "temp-k", name: "开尔文", symbol: "K", factor: 1, offset: -273.15)
            ]
        case .time:
            return [
                MathStudioUnit(id: "time-ms", name: "毫秒", symbol: "ms", factor: 0.001, offset: 0),
                MathStudioUnit(id: "time-s", name: "秒", symbol: "s", factor: 1, offset: 0),
                MathStudioUnit(id: "time-min", name: "分钟", symbol: "min", factor: 60, offset: 0),
                MathStudioUnit(id: "time-h", name: "小时", symbol: "h", factor: 3600, offset: 0),
                MathStudioUnit(id: "time-d", name: "天", symbol: "d", factor: 86400, offset: 0),
                MathStudioUnit(id: "time-w", name: "周", symbol: "周", factor: 604800, offset: 0)
            ]
        case .data:
            return [
                MathStudioUnit(id: "data-b", name: "字节", symbol: "B", factor: 1, offset: 0),
                MathStudioUnit(id: "data-kb", name: "千字节", symbol: "KB", factor: 1024, offset: 0),
                MathStudioUnit(id: "data-mb", name: "兆字节", symbol: "MB", factor: 1048576, offset: 0),
                MathStudioUnit(id: "data-gb", name: "吉字节", symbol: "GB", factor: 1073741824, offset: 0),
                MathStudioUnit(id: "data-tb", name: "太字节", symbol: "TB", factor: 1099511627776, offset: 0)
            ]
        case .area:
            return [
                MathStudioUnit(id: "area-cm2", name: "平方厘米", symbol: "cm²", factor: 0.0001, offset: 0),
                MathStudioUnit(id: "area-m2", name: "平方米", symbol: "m²", factor: 1, offset: 0),
                MathStudioUnit(id: "area-km2", name: "平方千米", symbol: "km²", factor: 1000000, offset: 0),
                MathStudioUnit(id: "area-ha", name: "公顷", symbol: "ha", factor: 10000, offset: 0),
                MathStudioUnit(id: "area-in2", name: "平方英寸", symbol: "in²", factor: 0.00064516, offset: 0),
                MathStudioUnit(id: "area-ft2", name: "平方英尺", symbol: "ft²", factor: 0.09290304, offset: 0),
                MathStudioUnit(id: "area-acre", name: "英亩", symbol: "acre", factor: 4046.8564224, offset: 0)
            ]
        }
    }

    static func convert(_ value: Double, from source: MathStudioUnit, to target: MathStudioUnit) -> Double {
        let base = value * source.factor + source.offset
        return (base - target.offset) / target.factor
    }
}

// MARK: - 历史记录

struct MathStudioHistoryItem: Identifiable, Codable {
    let id: UUID
    let expression: String
    let result: String
    let timestamp: Date

    init(expression: String, result: String) {
        self.id = UUID()
        self.expression = expression
        self.result = result
        self.timestamp = Date()
    }
}

// MARK: - 核心状态管理

final class MathStudioCore: ObservableObject {
    @Published var expression: String = ""
    @Published var result: String = "0"
    @Published var ans: Double = 0
    @Published var errorMessage: String?
    @Published var history: [MathStudioHistoryItem] = []

    @Published var selectedCategory: MathStudioUnitCategory = .length
    @Published var inputUnitIndex: Int = 0
    @Published var outputUnitIndex: Int = 1
    @Published var conversionInput: String = ""

    private let historyKey = "MathStudio.history.v1"
    private let ansKey = "MathStudio.ans.v1"

    init() {
        loadState()
    }

    // MARK: 计算器交互

    func appendToExpression(_ token: String) {
        expression += token
        errorMessage = nil
    }

    func backspace() {
        guard !expression.isEmpty else { return }
        expression.removeLast()
        errorMessage = nil
    }

    func clear() {
        expression = ""
        result = "0"
        errorMessage = nil
    }

    func evaluate() {
        let input = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        do {
            let value = try MathStudioCore.evaluateExpression(input, ans: ans)
            guard value.isFinite else {
                errorMessage = "结果超出可表示范围"
                result = "—"
                return
            }
            errorMessage = nil
            ans = value
            let text = MathStudioCore.format(value)
            result = text
            let item = MathStudioHistoryItem(expression: input, result: text)
            history.insert(item, at: 0)
            saveState()
        } catch {
            errorMessage = MathStudioCore.message(for: error)
            result = "—"
        }
    }

    static func evaluateExpression(_ input: String, ans: Double) throws -> Double {
        var parser = MathStudioParser(input: input, ans: ans)
        return try parser.parse()
    }

    // MARK: 换算交互

    var currentUnits: [MathStudioUnit] {
        MathStudioUnit.units(for: selectedCategory)
    }

    var convertedValueText: String {
        let units = currentUnits
        guard inputUnitIndex >= 0, inputUnitIndex < units.count else { return "—" }
        guard outputUnitIndex >= 0, outputUnitIndex < units.count else { return "—" }
        guard let value = Double(conversionInput) else { return "—" }
        let output = MathStudioUnit.convert(
            value,
            from: units[inputUnitIndex],
            to: units[outputUnitIndex]
        )
        return MathStudioCore.format(output)
    }

    func swapUnits() {
        let temporary = inputUnitIndex
        inputUnitIndex = outputUnitIndex
        outputUnitIndex = temporary
    }

    // MARK: 历史管理

    func removeHistory(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
        saveState()
    }

    func clearHistory() {
        history = []
        saveState()
    }

    // MARK: 持久化

    private func loadState() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: historyKey),
           let items = try? JSONDecoder().decode([MathStudioHistoryItem].self, from: data) {
            history = items
        }
        if defaults.object(forKey: ansKey) != nil {
            ans = defaults.double(forKey: ansKey)
        }
    }

    private func saveState() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: historyKey)
        }
        defaults.set(ans, forKey: ansKey)
    }

    // MARK: 格式化

    static func format(_ value: Double) -> String {
        if value.isNaN { return "未定义" }
        if value.isInfinite { return value > 0 ? "无穷大" : "负无穷大" }
        if value == 0 { return "0" }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 10
        formatter.minimumFractionDigits = 0
        let magnitude = abs(value)
        if magnitude >= 1e12 || magnitude < 1e-6 {
            formatter.numberStyle = .scientific
            formatter.maximumFractionDigits = 6
        }
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func message(for error: Error) -> String {
        guard let mathError = error as? MathStudioError else { return "计算出错" }
        switch mathError {
        case .invalidCharacter(let character):
            return "无法识别的字符：\(character)"
        case .syntaxError:
            return "表达式格式有误"
        case .divisionByZero:
            return "除数不能为零"
        case .unknownVariable(let name):
            return "未知变量：\(name)"
        case .unknownFunction(let name):
            return "未知函数：\(name)"
        case .mathError(let text):
            return text
        }
    }
}
