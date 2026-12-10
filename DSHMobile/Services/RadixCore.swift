import Foundation

// MARK: - 数据模型

/// 一条进制表示结果。
struct RadixEntry: Identifiable {
    let id = UUID()
    let label: String
    let value: String
}

enum RadixHistoryType: String, Codable {
    case convert = "进制转换"
    case codepoint = "码点查询"
    case bit = "位运算"
    case ip = "IP转换"
}

/// 转换历史记录（UserDefaults + Codable 持久化）。
struct RadixHistoryItem: Identifiable, Codable {
    let id: UUID
    let type: RadixHistoryType
    let input: String
    let output: String
    let detail: String
    let date: Date

    init(id: UUID = UUID(),
         type: RadixHistoryType,
         input: String,
         output: String,
         detail: String = "",
         date: Date = Date()) {
        self.id = id
        self.type = type
        self.input = input
        self.output = output
        self.detail = detail
        self.date = date
    }
}

/// 位运算种类。rawValue 为中文展示名，直接用于 Picker 与历史回填。
enum BitOperation: String, CaseIterable {
    case and = "AND 与"
    case or = "OR 或"
    case xor = "XOR 异或"
    case not = "NOT 取反"
    case leftShift = "左移 <<"
    case rightShift = "右移 >>"
}

/// 位运算的可视化结果。
struct BitOperationResult {
    let expression: String
    let lhsBinary: String
    let rhsBinary: String?
    let resultDecimal: Int
    let resultBinary: String
    let note: String
}

/// 一键预设的常见数值。
struct RadixPreset: Identifiable {
    let id = UUID()
    let label: String
    let value: Int
}

// MARK: - 核心逻辑

final class RadixCore {

    static let shared = RadixCore()
    private init() {}

    // MARK: 任意 2-36 进制转换

    /// Int → 任意进制字符串。系统 API 原生支持 2...36 且自动处理负号。
    func toString(_ value: Int, radix: Int, uppercase: Bool = true) -> String? {
        guard radix >= 2 && radix <= 36 else { return nil }
        return String(value, radix: radix, uppercase: uppercase)
    }

    /// 字符串 → Int（自己解析，逐位累加并检测溢出，全程安全无 trap）。
    func parse(_ text: String, radix: Int) -> Int? {
        guard radix >= 2 && radix <= 36 else { return nil }
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        var negative = false
        if s.hasPrefix("-") {
            negative = true
            s.removeFirst()
        } else if s.hasPrefix("+") {
            s.removeFirst()
        }
        guard !s.isEmpty else { return nil }

        var result = 0
        for ch in s.lowercased() {
            guard let digit = digitValue(ch), digit < radix else { return nil }
            let (multiplied, mulOverflow) = result.multipliedReportingOverflow(by: radix)
            if mulOverflow { return nil }
            let (added, addOverflow) = multiplied.addingReportingOverflow(digit)
            if addOverflow { return nil }
            result = added
        }

        if negative {
            // result 为正的幅值，最大为 Int.max，取负不会溢出。
            return -result
        }
        return result
    }

    /// 单个字符对应的数值（0-9、a-z）。
    private func digitValue(_ ch: Character) -> Int? {
        guard ch.unicodeScalars.count == 1, let scalar = ch.unicodeScalars.first else { return nil }
        let v = scalar.value
        if v >= 48 && v <= 57 { return Int(v - 48) }
        if v >= 97 && v <= 122 { return Int(v - 97) + 10 }
        return nil
    }

    /// 常用四种进制的表示（负号由系统 API 自动带上）。
    func radixRepresentations(of value: Int) -> [RadixEntry] {
        let raw: [(String, Int)] = [
            ("二进制", 2), ("八进制", 8), ("十进制", 10), ("十六进制", 16)
        ]
        return raw.compactMap { label, radix in
            guard let text = toString(value, radix: radix) else { return nil }
            return RadixEntry(label: label, value: text)
        }
    }

    // MARK: ASCII / Unicode 码点互查

    /// 文本中所有 Unicode 标量值（十进制）。
    func codePoints(of text: String) -> [Int] {
        text.unicodeScalars.map { Int($0.value) }
    }

    /// 码点 → 字符。使用可失败构造，自动过滤代理区与越界值。
    func character(fromCodePoint value: Int) -> String? {
        guard value >= 0, let scalar = Unicode.Scalar(UInt32(clamping: value)) else { return nil }
        return String(scalar)
    }

    /// 解析十进制或 0x 开头的十六进制码点输入。
    func parseCodePoint(_ text: String) -> Int? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("0x") {
            return Int(String(s.dropFirst(2)), radix: 16)
        }
        return Int(s, radix: 10)
    }

    /// 格式化的 U+XXXX 文本。
    func hexCodePoint(_ value: Int) -> String {
        String(format: "U+%04X", value)
    }

    // MARK: 位运算演示

    /// 以固定宽度展示补码二进制，并按每 8 位分组，便于观察过程。
    func binaryString(_ value: Int, width: Int = 32) -> String {
        let w = max(1, min(64, width))
        let full = UInt64(bitPattern: Int64(value))
        let bits: UInt64
        if w == 64 {
            bits = full
        } else {
            let mask: UInt64 = (UInt64(1) << UInt64(w)) - 1
            bits = full & mask
        }
        let raw = String(bits, radix: 2)
        let padded = String(repeating: "0", count: max(0, w - raw.count)) + raw
        var groups: [String] = []
        var idx = padded.startIndex
        while idx < padded.endIndex {
            let end = padded.index(idx, offsetBy: 8, limitedBy: padded.endIndex) ?? padded.endIndex
            groups.append(String(padded[idx..<end]))
            idx = end
        }
        return groups.joined(separator: " ")
    }

    /// 执行位运算。使用位掩码移位运算符 &<< / &>>，任何移位量都不会 trap。
    func bitOperation(_ op: BitOperation, lhs: Int, rhs: Int) -> BitOperationResult {
        let result: Int
        let expression: String
        let note: String
        var rhsBinary: String? = binaryString(rhs)

        switch op {
        case .and:
            result = lhs & rhs
            expression = "\(lhs) & \(rhs)"
            note = "按位与：只有对应位都为 1 时结果才为 1。"
        case .or:
            result = lhs | rhs
            expression = "\(lhs) | \(rhs)"
            note = "按位或：只要对应位有一个为 1，结果即为 1。"
        case .xor:
            result = lhs ^ rhs
            expression = "\(lhs) ^ \(rhs)"
            note = "按位异或：对应位不同为 1，相同为 0。"
        case .not:
            result = ~lhs
            expression = "~\(lhs)"
            note = "按位取反：每一位 0 变 1、1 变 0（结果为补码）。"
            rhsBinary = nil
        case .leftShift:
            result = lhs &<< rhs
            expression = "\(lhs) << \(rhs)"
            note = "左移 \(rhs) 位：低位补 0，高位按 \(Int.bitWidth) 位回绕（已做安全处理）。"
        case .rightShift:
            result = lhs &>> rhs
            expression = "\(lhs) >> \(rhs)"
            note = "右移 \(rhs) 位：按 \(Int.bitWidth) 位算术右移（已做安全处理）。"
        }

        return BitOperationResult(
            expression: expression,
            lhsBinary: binaryString(lhs),
            rhsBinary: rhsBinary,
            resultDecimal: result,
            resultBinary: binaryString(result),
            note: note
        )
    }

    // MARK: 快速预设

    let presets: [RadixPreset] = [
        RadixPreset(label: "0", value: 0),
        RadixPreset(label: "1", value: 1),
        RadixPreset(label: "10", value: 10),
        RadixPreset(label: "16", value: 16),
        RadixPreset(label: "255", value: 255),
        RadixPreset(label: "256", value: 256),
        RadixPreset(label: "1024", value: 1024),
        RadixPreset(label: "4096", value: 4096),
        RadixPreset(label: "65535", value: 65535),
        RadixPreset(label: "16777215", value: 16777215),
        RadixPreset(label: "2147483647", value: 2_147_483_647)
    ]

    // MARK: IP 地址与 32 位无符号整数互转

    /// 点分十进制 IP → UInt32；逐段校验 0...255，杜绝越界。
    func ipToUInt32(_ ip: String) -> UInt32? {
        let parts = ip.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard !part.isEmpty, let octet = Int(part), octet >= 0, octet <= 255 else { return nil }
            value = (value << 8) | UInt32(octet)
        }
        return value
    }

    /// UInt32 → 点分十进制 IP。
    func uint32ToIP(_ value: UInt32) -> String {
        let a = (value >> 24) & 0xFF
        let b = (value >> 16) & 0xFF
        let c = (value >> 8) & 0xFF
        let d = value & 0xFF
        return "\(a).\(b).\(c).\(d)"
    }

    // MARK: 历史记录（UserDefaults + Codable）

    private let historyKey = "RadixMaster.history.v1"
    private let maxHistoryCount = 50

    func loadHistory() -> [RadixHistoryItem] {
        guard let data = UserDefaults.standard.data(forKey: historyKey) else { return [] }
        do {
            return try JSONDecoder().decode([RadixHistoryItem].self, from: data)
        } catch {
            return []
        }
    }

    func saveHistory(_ items: [RadixHistoryItem]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: historyKey)
    }

    @discardableResult
    func addHistory(type: RadixHistoryType,
                    input: String,
                    output: String,
                    detail: String = "") -> [RadixHistoryItem] {
        var items = loadHistory()
        items.insert(RadixHistoryItem(type: type, input: input, output: output, detail: detail), at: 0)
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
