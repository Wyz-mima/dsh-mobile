import Foundation
import SwiftUI

// MARK: - 代码 Diff 视图（unified diff / 两段文本对比，红绿分色）
// 纯自研 LCS 行级 diff，无第三方依赖。建议放置：DSHMobile/Views/CodeDiffView.swift

struct DiffLine: Identifiable {
    enum Kind: String {
        case context, added, removed
    }

    let id: UUID
    let kind: Kind
    let text: String
    let oldNumber: Int?
    let newNumber: Int?

    init(kind: Kind, text: String, oldNumber: Int?, newNumber: Int?) {
        self.id = UUID()
        self.kind = kind
        self.text = text
        self.oldNumber = oldNumber
        self.newNumber = newNumber
    }
}

enum CodeDiff {

    /// 解析标准 unified diff（--- / +++ / @@ 包头自动忽略）
    static func unified(_ diff: String) -> [DiffLine] {
        var out: [DiffLine] = []
        var oldN = 0
        var newN = 0
        for raw in diff.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            guard let first = line.first else { continue }
            switch first {
            case "-":
                if line.hasPrefix("---") { continue }   // 文件头
                oldN += 1
                out.append(DiffLine(kind: .removed,
                                    text: String(line.dropFirst()),
                                    oldNumber: oldN, newNumber: nil))
            case "+":
                if line.hasPrefix("+++") { continue }
                newN += 1
                out.append(DiffLine(kind: .added,
                                    text: String(line.dropFirst()),
                                    oldNumber: nil, newNumber: newN))
            case " ":
                oldN += 1
                newN += 1
                out.append(DiffLine(kind: .context,
                                    text: String(line.dropFirst()),
                                    oldNumber: oldN, newNumber: newN))
            default:
                continue   // @@ 行号头、\ No newline 标记等
            }
        }
        return out
    }

    /// 两段纯文本的行级 LCS diff。超过 600 行时退化为全删全增，避免 O(n*m) 卡顿。
    static func compare(old: String, new: String) -> [DiffLine] {
        let a = old.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let b = new.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard a.count <= 600, b.count <= 600 else {
            var fallback: [DiffLine] = []
            for (i, l) in a.enumerated() {
                fallback.append(DiffLine(kind: .removed, text: l, oldNumber: i + 1, newNumber: nil))
            }
            for (i, l) in b.enumerated() {
                fallback.append(DiffLine(kind: .added, text: l, oldNumber: nil, newNumber: i + 1))
            }
            return fallback
        }

        let n = a.count
        let m = b.count
        var dp = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                dp[i][j] = a[i] == b[j]
                    ? dp[i + 1][j + 1] + 1
                    : max(dp[i + 1][j], dp[i][j + 1])
            }
        }

        var out: [DiffLine] = []
        var i = 0
        var j = 0
        var oldN = 0
        var newN = 0
        while i < n && j < m {
            if a[i] == b[j] {
                oldN += 1; newN += 1
                out.append(DiffLine(kind: .context, text: a[i], oldNumber: oldN, newNumber: newN))
                i += 1; j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                oldN += 1
                out.append(DiffLine(kind: .removed, text: a[i], oldNumber: oldN, newNumber: nil))
                i += 1
            } else {
                newN += 1
                out.append(DiffLine(kind: .added, text: b[j], oldNumber: nil, newNumber: newN))
                j += 1
            }
        }
        while i < n {
            oldN += 1
            out.append(DiffLine(kind: .removed, text: a[i], oldNumber: oldN, newNumber: nil))
            i += 1
        }
        while j < m {
            newN += 1
            out.append(DiffLine(kind: .added, text: b[j], oldNumber: nil, newNumber: newN))
            j += 1
        }
        return out
    }
}

@MainActor
struct CodeDiffView: View {
    let lines: [DiffLine]
    let title: String
    let fontSize: Double

    @State private var showContext = true

    init(unified diff: String, title: String = "代码差异", fontSize: Double = 12) {
        self.lines = CodeDiff.unified(diff)
        self.title = title
        self.fontSize = fontSize
    }

    init(old: String, new: String, title: String = "代码差异", fontSize: Double = 12) {
        self.lines = CodeDiff.compare(old: old, new: new)
        self.title = title
        self.fontSize = fontSize
    }

    private var visible: [DiffLine] {
        showContext ? lines : lines.filter { $0.kind != .context }
    }

    private var addedCount: Int { lines.filter { $0.kind == .added }.count }
    private var removedCount: Int { lines.filter { $0.kind == .removed }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(title).font(.caption.bold())
                Spacer()
                Text("+\(addedCount)").font(.caption2).foregroundStyle(.green)
                Text("−\(removedCount)").font(.caption2).foregroundStyle(.red)
                Button {
                    showContext.toggle()
                } label: {
                    Image(systemName: showContext ? "eye" : "eye.slash")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(visible) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(line.oldNumber.map { String($0) } ?? "")
                                .frame(width: 26, alignment: .trailing)
                            Text(line.newNumber.map { String($0) } ?? "")
                                .frame(width: 26, alignment: .trailing)
                            Text(symbol(for: line.kind))
                                .frame(width: 10, alignment: .center)
                            Text(line.text)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .font(.system(size: CGFloat(fontSize), design: .monospaced))
                        .padding(.vertical, 1)
                        .padding(.horizontal, 4)
                        .background(background(for: line.kind))
                    }
                }
            }
            .background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private func background(for kind: DiffLine.Kind) -> Color {
        switch kind {
        case .added: return .green.opacity(0.18)
        case .removed: return .red.opacity(0.18)
        case .context: return .clear
        }
    }

    private func symbol(for kind: DiffLine.Kind) -> String {
        switch kind {
        case .added: return "+"
        case .removed: return "−"
        case .context: return " "
        }
    }
}
