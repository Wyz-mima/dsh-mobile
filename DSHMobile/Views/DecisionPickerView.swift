import Foundation
import SwiftUI

/// 抽签与决策助手主界面
/// 无参初始化：DecisionPickerView()
struct DecisionPickerView: View {
    @StateObject private var core = DecisionPickerCore()
    @State private var selectedTab: Int = 0
    @State private var wheelAngle: Double = 0
    @State private var newName: String = ""
    @State private var batchText: String = ""
    @State private var showResult: Bool = false

    /// 转盘配色
    private static let palette: [Color] = [
        .blue, .purple, .pink, .red, .orange, .green, .teal, .indigo
    ]

    /// 历史时间格式
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter
    }()

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("功能", selection: $selectedTab) {
                    Text("转盘抽签").tag(0)
                    Text("名单管理").tag(1)
                    Text("硬币骰子").tag(2)
                    Text("历史记录").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                content
            }
            .navigationTitle("决策助手")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空历史") {
                        core.clearHistory()
                    }
                }
            }
        }
    }

    // MARK: - 分区

    @ViewBuilder
    private var content: some View {
        switch selectedTab {
        case 0:
            wheelTab
        case 1:
            listTab
        case 2:
            coinDiceTab
        default:
            historyTab
        }
    }

    // MARK: - 转盘抽签

    private var wheelTab: some View {
        ScrollView {
            VStack(spacing: 20) {
                wheelArea
                    .frame(height: 280)
                    .padding(.horizontal, 24)

                VStack(spacing: 10) {
                    Text("抽取模式")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Picker("抽取模式", selection: modeBinding) {
                        Text("单个抽取").tag(DPDrawMode.single)
                        Text("不重复序列").tag(DPDrawMode.unique)
                    }
                    .pickerStyle(.segmented)

                    if core.drawMode == .unique {
                        HStack {
                            Text("本轮剩余 \(core.remainingPool.count) / \(core.candidates.count)")
                            Spacer()
                            Button("重置本轮") {
                                core.resetRemainingPool()
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal)

                Button {
                    performDraw()
                } label: {
                    Text("开始抽取")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal)
                .disabled(core.candidates.isEmpty)

                if !core.lastResult.isEmpty {
                    VStack(spacing: 6) {
                        Text("中奖结果")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(core.lastResult)
                            .font(.title)
                            .fontWeight(.bold)
                            .foregroundColor(.orange)
                            .scaleEffect(showResult ? 1.12 : 1.0)
                    }
                    .padding()
                }

                if core.candidates.isEmpty {
                    Text("名单为空，请先在「名单管理」添加候选")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical)
        }
    }

    /// 转盘与固定指针
    private var wheelArea: some View {
        ZStack {
            if core.candidates.isEmpty {
                Circle()
                    .fill(Color.gray.opacity(0.15))
                    .overlay(
                        Text("暂无候选")
                            .foregroundStyle(.secondary)
                    )
                    .padding(24)
            } else {
                Canvas { context, size in
                    Self.drawWheel(
                        context: context,
                        size: size,
                        names: core.candidates,
                        highlight: core.wheelHighlightIndex
                    )
                }
                .rotationEffect(.degrees(wheelAngle))

                // 顶部固定指针，不随转盘旋转
                Image(systemName: "triangle.fill")
                    .font(.title)
                    .foregroundColor(.red)
                    .rotationEffect(.degrees(180))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }

    /// 用 Canvas 绘制扇形转盘，参数类型写全避免推断超时
    private static func drawWheel(
        context: GraphicsContext,
        size: CGSize,
        names: [String],
        highlight: Int?
    ) {
        let count: Int = max(names.count, 1)
        let slice: Double = 360.0 / Double(count)
        let center: CGPoint = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
        let radius: CGFloat = min(size.width, size.height) / 2.0 - 6.0

        for (index, name) in names.enumerated() {
            let start: Double = -90.0 + Double(index) * slice
            let end: Double = start + slice

            var wedge = Path()
            wedge.move(to: center)
            wedge.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(start),
                endAngle: .degrees(end),
                clockwise: false
            )
            wedge.closeSubpath()

            let isWin: Bool = (highlight == Optional(index))
            let baseColor: Color = palette[index % palette.count]
            context.fill(wedge, with: .color(isWin ? Color.yellow : baseColor))
            context.stroke(
                wedge,
                with: .color(Color.white.opacity(0.75)),
                lineWidth: isWin ? 3.0 : 1.0
            )

            // 扇区文字：用 GraphicsContext 绘制 AttributedString（iOS 17 稳定 API）
            let mid: Double = start + slice / 2.0
            let radians: Double = mid * Double.pi / 180.0
            let textRadius: CGFloat = radius * 0.62
            let tx: CGFloat = center.x + CGFloat(cos(radians)) * textRadius
            let ty: CGFloat = center.y + CGFloat(sin(radians)) * textRadius
            var attr = AttributedString(name)
            attr.font = Font.system(size: 13, weight: .semibold)
            attr.foregroundColor = isWin ? .black : .white
            context.draw(attr, at: CGPoint(x: tx, y: ty), anchor: .center)
        }
    }

    /// 执行一次抽签并旋转转盘到中奖扇区
    private func performDraw() {
        guard let picked = core.draw() else { return }
        if let index = core.candidates.firstIndex(of: picked) {
            spinWheel(to: index)
        }
        withAnimation(.easeOut(duration: 0.35)) {
            showResult = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            withAnimation(.easeOut(duration: 0.25)) {
                showResult = false
            }
        }
    }

    /// 计算旋转角：多圈缓出，最终停在中奖项
    private func spinWheel(to index: Int) {
        let count: Int = max(core.candidates.count, 1)
        let slice: Double = 360.0 / Double(count)
        let winnerCenter: Double = -90.0 + (Double(index) + 0.5) * slice
        var delta: Double = (-90.0 - winnerCenter).truncatingRemainder(dividingBy: 360.0)
        if delta < 0 { delta += 360.0 }
        let target: Double = wheelAngle + 4.0 * 360.0 + delta
        withAnimation(.easeOut(duration: 2.2)) {
            wheelAngle = target
        }
    }

    /// 模式绑定：切换时重置不重复池
    private var modeBinding: Binding<DPDrawMode> {
        Binding(
            get: { self.core.drawMode },
            set: { newMode in self.core.updateDrawMode(newMode) }
        )
    }

    // MARK: - 名单管理

    private var listTab: some View {
        VStack(spacing: 14) {
            HStack {
                TextField("输入候选名称", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        addName()
                    }
                Button("添加") {
                    addName()
                }
                .buttonStyle(.borderedProminent)
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal)

            VStack(alignment: .leading, spacing: 8) {
                Text("批量导入（换行 / 逗号 / 顿号分隔）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $batchText)
                    .frame(height: 90)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                    )
                Button("导入到名单") {
                    core.importBatch(batchText)
                    batchText = ""
                }
                .buttonStyle(.bordered)
                .disabled(batchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal)

            HStack {
                Text("候选名单（\(core.candidates.count) 位）")
                    .font(.headline)
                Spacer()
                Button("清空") {
                    core.clearCandidates()
                }
                .foregroundColor(.red)
            }
            .padding(.horizontal)

            if core.candidates.isEmpty {
                Spacer()
                Text("还没有候选，先添加一个吧")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(core.candidates, id: \.self) { name in
                        HStack {
                            Image(systemName: "person.circle.fill")
                                .foregroundColor(.blue)
                            Text(name)
                            Spacer()
                        }
                    }
                    .onDelete { offsets in
                        core.removeCandidates(at: offsets)
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .padding(.vertical, 8)
    }

    private func addName() {
        core.addCandidate(newName)
        newName = ""
    }

    // MARK: - 硬币骰子

    private var coinDiceTab: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 14) {
                    Text("抛硬币").font(.headline)
                    ZStack {
                        Circle()
                            .fill(core.coinResult == "正面" ? Color.orange : Color.blue)
                            .frame(width: 120, height: 120)
                        Text(core.coinResult.isEmpty ? "?" : core.coinResult)
                            .font(.title)
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                    }
                    Button("抛一次") {
                        core.flipCoin()
                    }
                    .buttonStyle(.borderedProminent)
                }

                Divider()

                VStack(spacing: 14) {
                    Text("掷骰子").font(.headline)
                    ZStack {
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color.white)
                            .frame(width: 120, height: 120)
                            .shadow(radius: 4)
                        if core.diceResult > 0 {
                            DPDiceFace(value: core.diceResult)
                        } else {
                            Text("?")
                                .font(.title)
                                .foregroundColor(.gray)
                        }
                    }
                    Button("掷一次") {
                        core.rollDice()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding()
        }
    }

    // MARK: - 历史记录

    private var historyTab: some View {
        Group {
            if core.history.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("暂无抽签历史")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                List {
                    ForEach(core.history) { record in
                        HStack(spacing: 12) {
                            Image(systemName: icon(for: record.kind))
                                .foregroundColor(.blue)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.result)
                                    .font(.headline)
                                Text(record.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Self.timeFormatter.string(from: record.createdAt))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { offsets in
                        core.removeHistory(at: offsets)
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }

    private func icon(for kind: String) -> String {
        switch kind {
        case "硬币":
            return "dollarsign.circle"
        case "骰子":
            return "square.grid.3x3.fill"
        default:
            return "checkmark.circle"
        }
    }
}

// MARK: - 骰子点数视图

/// 根据点数在 3x3 网格中点亮对应圆点
private struct DPDiceFace: View {
    let value: Int

    private let layout: [Int: [Int]] = [
        1: [4],
        2: [0, 8],
        3: [0, 4, 8],
        4: [0, 2, 6, 8],
        5: [0, 2, 4, 6, 8],
        6: [0, 2, 3, 5, 6, 8]
    ]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(0..<3) { row in
                HStack(spacing: 12) {
                    ForEach(0..<3) { col in
                        Circle()
                            .fill(isActive(row * 3 + col) ? Color.black : Color.clear)
                            .frame(width: 14, height: 14)
                    }
                }
            }
        }
    }

    private func isActive(_ index: Int) -> Bool {
        (layout[value] ?? []).contains(index)
    }
}
