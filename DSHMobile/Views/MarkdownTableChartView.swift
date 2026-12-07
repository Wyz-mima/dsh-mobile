//
//  MarkdownTableChartView.swift
//  DSHMobile
//
//  让 AI 输出「数据可视化」：扫描回答里的 Markdown 表格，自动识别数值列并渲染图表。
//  解析结果为 DSHMarkdownTable；视图支持柱状 / 折线切换、多表切换、主题色联动。
//  纯本地解析，不调用任何模型或网络。Swift 5.9 / iOS 17+。
//

import SwiftUI
import Charts

// MARK: - 解析结果

struct DSHMarkdownTable {
    var headers: [String]
    var rows: [[String]]
    var numericColumns: [Int]      // 下标从 1 开始（第 0 列视为类别标签）
}

enum DSHMarkdownTableParser {
    /// 从一段 Markdown 中抽取所有表格。
    static func parse(_ markdown: String) -> [DSHMarkdownTable] {
        let lines = markdown.components(separatedBy: .newlines)
        var tables: [DSHMarkdownTable] = []
        var i = 0

        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            guard isRow(line), i + 1 < lines.count, isSeparator(lines[i + 1]) else {
                i += 1
                continue
            }

            let headers = cells(of: line)
            i += 2

            var rows: [[String]] = []
            while i < lines.count {
                let candidate = lines[i].trimmingCharacters(in: .whitespaces)
                guard isRow(candidate) else { break }
                let row = cells(of: candidate)
                if row.count == headers.count { rows.append(row) }
                i += 1
            }

            var numeric: [Int] = []
            if !rows.isEmpty {
                let threshold = max(1, Int(Double(rows.count) * 0.6))
                if headers.count > 1 {
                    for col in 1..<headers.count {
                        let hits = rows.filter { col < $0.count && number($0[col]) != nil }.count
                        if hits >= threshold { numeric.append(col) }
                    }
                }
            }
            tables.append(DSHMarkdownTable(headers: headers, rows: rows, numericColumns: numeric))
        }
        return tables
    }

    /// 去掉千分位逗号、百分号与空格后转 Double。
    static func number(_ raw: String) -> Double? {
        let cleaned = raw
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? nil : Double(cleaned)
    }

    private static func isRow(_ line: String) -> Bool {
        line.hasPrefix("|") && line.hasSuffix("|") && line.count > 2
    }

    private static func cells(of line: String) -> [String] {
        let inner = String(line.dropFirst().dropLast())
        return inner.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isSeparator(_ rawLine: String) -> Bool {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        guard isRow(line) else { return false }
        let parts = cells(of: line)
        guard !parts.isEmpty else { return false }
        return parts.allSatisfy { part in
            let core = part.replacingOccurrences(of: ":", with: "")
            return !core.isEmpty && core.allSatisfy { $0 == "-" }
        }
    }
}

// MARK: - 视图

@MainActor
struct MarkdownTableChartView: View {
    @Environment(\.appTheme) private var theme
    let markdown: String

    @State private var tableIndex: Int = 0
    @State private var column: Int = 1
    @State private var asLine = false

    private var tables: [DSHMarkdownTable] { DSHMarkdownTableParser.parse(markdown) }

    private var current: DSHMarkdownTable? {
        tables.indices.contains(tableIndex) ? tables[tableIndex] : tables.first
    }

    private struct TableRow: Identifiable {
        let id = UUID()
        let cells: [String]
    }

    private func rows(of table: DSHMarkdownTable) -> [TableRow] {
        table.rows.map { TableRow(cells: $0) }
    }

    private var effectiveColumn: Int {
        guard let t = current else { return 1 }
        return t.numericColumns.contains(column) ? column : (t.numericColumns.first ?? 1)
    }

    private func value(at row: [String]) -> Double {
        guard effectiveColumn < row.count else { return 0 }
        return DSHMarkdownTableParser.number(row[effectiveColumn]) ?? 0
    }

    private func label(at row: [String]) -> String {
        row.first ?? "-"
    }

    var body: some View {
        Group {
            if let table = current, !table.numericColumns.isEmpty, !table.rows.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("表格数据图表", systemImage: "chart.bar.xaxis")
                            .font(.headline)
                        Spacer()
                        if tables.count > 1 {
                            Picker("表格", selection: $tableIndex) {
                                ForEach(tables.indices, id: \.self) { i in Text("表 \(i + 1)").tag(i) }
                            }
                            .pickerStyle(.menu)
                        }
                    }

                    HStack {
                        Picker("数值列", selection: $column) {
                            ForEach(table.numericColumns, id: \.self) { col in
                                if col < table.headers.count {
                                    Text(table.headers[col]).tag(col)
                                }
                            }
                        }
                        .pickerStyle(.menu)

                        Picker("类型", selection: $asLine) {
                            Text("柱状").tag(false)
                            Text("折线").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }

                    if asLine {
                        Chart {
                            ForEach(rows(of: table)) { row in
                                LineMark(
                                    x: .value("类别", label(at: row.cells)),
                                    y: .value("数值", value(at: row.cells))
                                )
                                .foregroundStyle(theme.accent)
                            }
                        }
                        .frame(height: 180)
                    } else {
                        Chart {
                            ForEach(rows(of: table)) { row in
                                BarMark(
                                    x: .value("类别", label(at: row.cells)),
                                    y: .value("数值", value(at: row.cells))
                                )
                                .foregroundStyle(theme.accent.opacity(0.85))
                            }
                        }
                        .frame(height: 180)
                    }

                    Text("数值由表格文本本地解析（支持千分位与百分号），仅供直观查看。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}
