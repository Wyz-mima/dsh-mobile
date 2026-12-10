import SwiftUI
import UIKit

// MARK: - 主视图

struct RadixView: View {
    private enum Tab: String, CaseIterable {
        case convert = "进制转换"
        case codepoint = "码点查询"
        case bit = "位运算"
        case tools = "快捷工具"
    }

    @State private var tab: Tab = .convert

    // 进制转换
    @State private var inputText = ""
    @State private var sourceRadix = 10
    @State private var targetRadix = 16
    @State private var convertResults: [RadixEntry] = []
    @State private var customResult = ""
    @State private var convertError = ""

    // 码点查询
    @State private var codeMode = 0
    @State private var charInput = ""
    @State private var pointInput = ""
    @State private var codeResult = ""
    @State private var codeError = ""

    // 位运算
    @State private var lhsText = ""
    @State private var rhsText = ""
    @State private var bitOp: BitOperation = .and
    @State private var bitResult: BitOperationResult?
    @State private var bitError = ""

    // 快捷工具
    @State private var ipMode = 0
    @State private var ipInput = ""
    @State private var intInput = ""
    @State private var toolResult = ""
    @State private var toolError = ""

    @State private var history: [RadixHistoryItem] = []

    private let core = RadixCore.shared
    init() {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    tabSwitch
                    switch tab {
                    case .convert: convertSection
                    case .codepoint: codepointSection
                    case .bit: bitSection
                    case .tools: toolsSection
                    }
                    historySection
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("进制转换大师")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空历史") {
                        core.clearHistory()
                        history = []
                    }
                    .font(.caption)
                    .disabled(history.isEmpty)
                }
            }
            .onAppear { history = core.loadHistory() }
        }
    }

    // MARK: 顶部切换

    private var tabSwitch: some View {
        Picker("功能", selection: $tab) {
            ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    // MARK: 进制转换

    private var convertSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            RadixSectionHeader(title: "整数进制互转", systemImage: "number")
            Text("支持负数与 2-36 任意进制；源进制可选二 / 八 / 十 / 十六进制。")
                .font(.caption).foregroundStyle(.secondary)

            TextField("输入数字，例如 255 或 -FF", text: $inputText)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.asciiCapable)
                .autocapitalization(.none)
                .autocorrectionDisabled(true)

            Picker("源进制", selection: $sourceRadix) {
                ForEach([2, 8, 10, 16], id: \.self) { Text("\($0) 进制").tag($0) }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 12) {
                Button("开始转换") { performConvert(record: true) }
                    .buttonStyle(.borderedProminent)
                Button("清空") {
                    inputText = ""
                    convertResults = []
                    customResult = ""
                    convertError = ""
                }
                .buttonStyle(.bordered)
            }

            if !convertError.isEmpty {
                Text(convertError).font(.caption).foregroundStyle(.red)
            }

            if !convertResults.isEmpty {
                VStack(spacing: 10) {
                    ForEach(convertResults) { entry in
                        RadixValueRow(label: entry.label, value: entry.value)
                    }
                }
                .padding(12)
                .background(resultGradient)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: convertResults.count)
            }

            Stepper(value: $targetRadix, in: 2...36) {
                Text("自定义目标进制：\(targetRadix) 进制")
                    .font(.subheadline.weight(.medium))
            }
            if !customResult.isEmpty {
                RadixValueRow(label: "结果", value: customResult)
                    .padding(10)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Button("复制自定义结果") {
                    UIPasteboard.general.string = customResult
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func performConvert(record: Bool) {
        convertError = ""
        convertResults = []
        customResult = ""
        guard let value = core.parse(inputText, radix: sourceRadix) else {
            convertError = "无法解析：请输入 \(sourceRadix) 进制的有效数字（0-9、a-z，可带正负号）。"
            return
        }
        convertResults = core.radixRepresentations(of: value)
        customResult = core.toString(value, radix: targetRadix) ?? ""
        if record {
            let hex = core.toString(value, radix: 16) ?? ""
            history = core.addHistory(type: .convert,
                                      input: inputText,
                                      output: "0x\(hex)",
                                      detail: "\(sourceRadix)")
        }
    }

    // MARK: 码点查询

    private var codepointSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            RadixSectionHeader(title: "ASCII / Unicode 码点", systemImage: "character")
            Picker("方向", selection: $codeMode) {
                Text("字符 → 码点").tag(0)
                Text("码点 → 字符").tag(1)
            }
            .pickerStyle(.segmented)

            if codeMode == 0 {
                TextField("输入一个或多个字符", text: $charInput)
                    .textFieldStyle(.roundedBorder)
                    .autocapitalization(.none)
                    .autocorrectionDisabled(true)
                Button("查询码点") { performCode(record: true) }
                    .buttonStyle(.borderedProminent)
            } else {
                TextField("输入码点，如 65 或 0x1F600", text: $pointInput)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.asciiCapable)
                    .autocapitalization(.none)
                    .autocorrectionDisabled(true)
                Button("查询字符") { performCode(record: true) }
                    .buttonStyle(.borderedProminent)
            }

            if !codeError.isEmpty {
                Text(codeError).font(.caption).foregroundStyle(.red)
            }
            if !codeResult.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(codeResult.split(separator: "\n").map(String.init), id: \.self) { line in
                        Text(line)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(12)
                .background(resultGradient)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding()
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func performCode(record: Bool) {
        codeError = ""
        codeResult = ""
        if codeMode == 0 {
            guard !charInput.isEmpty else {
                codeError = "请输入要查询的字符。"
                return
            }
            let lines = charInput.unicodeScalars.map { scalar in
                "字符 \(String(scalar))　十进制 \(scalar.value)　\(core.hexCodePoint(Int(scalar.value)))"
            }
            codeResult = lines.joined(separator: "\n")
            if record {
                history = core.addHistory(type: .codepoint,
                                          input: charInput,
                                          output: core.hexCodePoint(Int(charInput.unicodeScalars.first?.value ?? 0)),
                                          detail: "char2point")
            }
        } else {
            guard let value = core.parseCodePoint(pointInput),
                  let ch = core.character(fromCodePoint: value) else {
                codeError = "无效码点：请输入 0...1114111 的十进制数，或 0x 开头的十六进制数。"
                return
            }
            codeResult = "字符：\(ch)\n十进制：\(value)\n十六进制：\(core.hexCodePoint(value))"
            if record {
                history = core.addHistory(type: .codepoint,
                                          input: pointInput,
                                          output: ch,
                                          detail: "point2char")
            }
        }
    }

    // MARK: 位运算

    private var bitSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            RadixSectionHeader(title: "位运算演示", systemImage: "binary")
            Text("输入两个整数选择运算，查看补码二进制过程与结果（按 32 位展示）。")
                .font(.caption).foregroundStyle(.secondary)

            HStack(spacing: 10) {
                TextField("整数 A", text: $lhsText)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.numbersAndPunctuation)
                TextField("整数 B（NOT 可留空）", text: $rhsText)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.numbersAndPunctuation)
            }

            Picker("运算", selection: $bitOp) {
                ForEach(BitOperation.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.menu)

            Button("执行运算") { performBit(record: true) }
                .buttonStyle(.borderedProminent)

            if !bitError.isEmpty {
                Text(bitError).font(.caption).foregroundStyle(.red)
            }
            if let result = bitResult {
                bitResultView(result)
            }
        }
        .padding()
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func bitResultView(_ result: BitOperationResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("表达式：\(result.expression)")
                .font(.system(.subheadline, design: .monospaced).weight(.bold))
            RadixValueRow(label: "A 二进制", value: result.lhsBinary)
            if let rhs = result.rhsBinary {
                RadixValueRow(label: "B 二进制", value: rhs)
            }
            RadixValueRow(label: "结果二进制", value: result.resultBinary)
            RadixValueRow(label: "结果十进制", value: "\(result.resultDecimal)")
            Text(result.note).font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(resultGradient)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: result.expression)
    }

    private func performBit(record: Bool) {
        bitError = ""
        bitResult = nil
        let a = lhsText.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = rhsText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let lhs = Int(a) else {
            bitError = "整数 A 无效，请输入合法的十进制整数。"
            return
        }
        let rhs: Int
        if bitOp == .not {
            rhs = 0
        } else {
            guard let parsed = Int(b) else {
                bitError = "整数 B 无效，请输入合法的十进制整数。"
                return
            }
            rhs = parsed
        }
        let result = core.bitOperation(bitOp, lhs: lhs, rhs: rhs)
        bitResult = result
        if record {
            history = core.addHistory(type: .bit,
                                      input: "\(lhs)",
                                      output: "\(result.resultDecimal)",
                                      detail: "\(bitOp.rawValue)|\(rhs)")
        }
    }

    // MARK: 快捷工具

    private var toolsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            RadixSectionHeader(title: "常见数值预设", systemImage: "bolt.fill")
            Text("点击预设即可回填到「进制转换」页查看各进制表示。")
                .font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                ForEach(core.presets) { preset in
                    Button {
                        tab = .convert
                        inputText = "\(preset.value)"
                        sourceRadix = 10
                        performConvert(record: true)
                    } label: {
                        VStack(spacing: 4) {
                            Text(preset.label)
                                .font(.system(.subheadline, design: .monospaced).weight(.bold))
                            Text("十进制")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                }
            }

            Divider()

            RadixSectionHeader(title: "IP 地址 ↔ 32 位整数", systemImage: "network")
            Picker("方向", selection: $ipMode) {
                Text("IP → 整数").tag(0)
                Text("整数 → IP").tag(1)
            }
            .pickerStyle(.segmented)

            if ipMode == 0 {
                TextField("例如 192.168.1.1", text: $ipInput)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.decimalPad)
                    .autocapitalization(.none)
                    .autocorrectionDisabled(true)
            } else {
                TextField("0...4294967295", text: $intInput)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.numberPad)
            }
            Button("开始转换") { performTool(record: true) }
                .buttonStyle(.borderedProminent)

            if !toolError.isEmpty {
                Text(toolError).font(.caption).foregroundStyle(.red)
            }
            if !toolResult.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(toolResult.split(separator: "\n").map(String.init), id: \.self) { line in
                        Text(line)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(12)
                .background(resultGradient)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding()
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func performTool(record: Bool) {
        toolError = ""
        toolResult = ""
        if ipMode == 0 {
            guard let value = core.ipToUInt32(ipInput) else {
                toolError = "IP 格式无效：需为 4 段，每段 0-255。"
                return
            }
            let hex = String(format: "0x%08X", value)
            let binary = core.binaryString(Int(value), width: 32)
            toolResult = "无符号整数：\(value)\n十六进制：\(hex)\n二进制：\(binary)"
            if record {
                history = core.addHistory(type: .ip,
                                          input: ipInput,
                                          output: "\(value)",
                                          detail: "ip2int")
            }
        } else {
            let s = intInput.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let value = UInt32(s) else {
                toolError = "整数无效：请输入 0...4294967295 之间的整数。"
                return
            }
            let ip = core.uint32ToIP(value)
            toolResult = "IP 地址：\(ip)"
            if record {
                history = core.addHistory(type: .ip,
                                          input: intInput,
                                          output: ip,
                                          detail: "int2ip")
            }
        }
    }

    // MARK: 历史记录

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                RadixSectionHeader(title: "转换历史", systemImage: "clock.arrow.circlepath")
                Spacer()
                if !history.isEmpty {
                    Button("清空") {
                        core.clearHistory()
                        history = []
                    }
                    .font(.caption)
                }
            }
            if history.isEmpty {
                Text("暂无记录，转换后会自动保存，可点击记录回填。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(history) { item in
                    historyRow(item)
                }
            }
        }
        .padding()
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func historyRow(_ item: RadixHistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.type.rawValue)
                    .font(.caption2.weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.blue)
                    .clipShape(Capsule())
                Spacer()
                Text(item.date, style: .time)
                    .font(.caption2).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 6) {
                Text("输入：").font(.caption).foregroundStyle(.secondary)
                Text(item.input).font(.system(.caption, design: .monospaced)).lineLimit(2)
            }
            HStack(alignment: .top, spacing: 6) {
                Text("结果：").font(.caption).foregroundStyle(.secondary)
                Text(item.output).font(.system(.caption, design: .monospaced)).lineLimit(2)
            }
            Button("回填") { backfill(item) }
                .font(.caption)
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    /// 回填历史：把记录的参数写回对应功能并重新计算，但不重复写入历史。
    private func backfill(_ item: RadixHistoryItem) {
        switch item.type {
        case .convert:
            tab = .convert
            inputText = item.input
            sourceRadix = Int(item.detail) ?? 10
            performConvert(record: false)
        case .codepoint:
            tab = .codepoint
            if core.parseCodePoint(item.input) != nil {
                codeMode = 1
                pointInput = item.input
            } else {
                codeMode = 0
                charInput = item.input
            }
            performCode(record: false)
        case .bit:
            tab = .bit
            lhsText = item.input
            let parts = item.detail.split(separator: "|", maxSplits: 1)
            if parts.count == 2 {
                bitOp = BitOperation(rawValue: String(parts[0])) ?? .and
                rhsText = String(parts[1])
            }
            performBit(record: false)
        case .ip:
            tab = .tools
            if item.detail == "ip2int" {
                ipMode = 0
                ipInput = item.input
            } else {
                ipMode = 1
                intInput = item.input
            }
            performTool(record: false)
        }
    }

    // MARK: 通用样式

    private var cardBackground: some View {
        LinearGradient(colors: [Color(.secondarySystemBackground), Color(.systemBackground)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var resultGradient: some View {
        LinearGradient(colors: [Color.blue.opacity(0.12), Color.purple.opacity(0.12)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - 子视图

private struct RadixSectionHeader: View {
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(.blue)
            Text(title).font(.headline)
        }
    }
}

private struct RadixValueRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.caption).foregroundStyle(.secondary)
                .frame(width: 76, alignment: .leading)
            Text(value)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
