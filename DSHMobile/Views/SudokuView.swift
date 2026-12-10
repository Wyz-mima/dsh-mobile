import SwiftUI

// MARK: - 主视图
struct SudokuView: View {
    @StateObject private var core = SudokuCore()
    @State private var showingNewGame = false
    @State private var showComplete = false
    @State private var showCheckResult = false
    @State private var checkMessage = ""

    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 9)
    private let padColumns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 9)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    statusBar
                    boardView
                    numberPad
                    actionRow
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("数独解谜器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("新游戏") { showingNewGame = true }
                }
            }
            .sheet(isPresented: $showingNewGame) {
                NewGameSheet(core: core)
            }
            .alert("恭喜完成！", isPresented: $showComplete) {
                Button("好的", role: .cancel) { }
                Button("再来一局") { core.newGame(difficulty: core.difficulty) }
            } message: {
                Text("用时 \(timeString(core.elapsedSeconds))，表现很棒！")
            }
            .alert("检查结果", isPresented: $showCheckResult) {
                Button("知道了", role: .cancel) { }
            } message: {
                Text(checkMessage)
            }
            .onAppear {
                core.loadIfAvailable()
            }
            .onChange(of: core.isComplete) { newValue in
                if newValue { showComplete = true }
            }
        }
    }

    // MARK: 状态栏
    private var statusBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("难度：\(core.difficulty.rawValue)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Text("用时 \(timeString(core.elapsedSeconds))")
                    .font(.headline)
                    .monospacedDigit()
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("错误 \(core.mistakes) 次")
                    .font(.subheadline)
                    .foregroundColor(core.mistakes > 0 ? .red : .secondary)
                Text("剩余 \(core.board.filter { $0 == 0 }.count) 格")
                    .font(.headline)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: 棋盘
    private var boardView: some View {
        LazyVGrid(columns: gridColumns, spacing: 0) {
            ForEach(0..<81, id: \.self) { idx in
                SudokuCellView(
                    value: core.board[idx],
                    isGiven: core.puzzle[idx] != 0,
                    isSelected: core.selectedIndex == idx,
                    isConflict: core.conflicts(at: idx),
                    isHighlighted: core.selectedValue != 0
                        && core.board[idx] == core.selectedValue
                        && core.selectedIndex != idx,
                    showTop: (idx / 9) % 3 == 0,
                    showLeft: (idx % 9) % 3 == 0,
                    showBottom: idx / 9 == 8,
                    showRight: idx % 9 == 8,
                    action: { core.select(index: idx) }
                )
            }
        }
        .padding(5)
        .background(Color(.systemBackground))
        .cornerRadius(10)
        .shadow(radius: 2)
    }

    // MARK: 数字键盘
    private var numberPad: some View {
        LazyVGrid(columns: padColumns, spacing: 8) {
            ForEach(1...9, id: \.self) { n in
                Button {
                    core.input(number: n)
                } label: {
                    Text("\(n)")
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.accentColor.opacity(0.12))
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: 功能按钮
    private var actionRow: some View {
        HStack(spacing: 10) {
            actionButton("撤销", icon: "arrow.uturn.backward") { core.undo() }
            actionButton("擦除", icon: "eraser") { core.erase() }
            actionButton("提示", icon: "lightbulb") { core.hint() }
            actionButton("检查", icon: "checkmark.circle") {
                if core.isComplete {
                    checkMessage = "已全部完成，答案正确！"
                } else {
                    let wrong = core.wrongCount()
                    checkMessage = wrong == 0
                        ? "目前填写都正确，继续加油！"
                        : "发现 \(wrong) 处错误，请检查红色数字。"
                }
                showCheckResult = true
            }
        }
    }

    private func actionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.title3)
                Text(title)
                    .font(.caption)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    private func timeString(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

// MARK: - 单元格
struct SudokuCellView: View {
    let value: Int
    let isGiven: Bool
    let isSelected: Bool
    let isConflict: Bool
    let isHighlighted: Bool
    let showTop: Bool
    let showLeft: Bool
    let showBottom: Bool
    let showRight: Bool
    let action: () -> Void

    var body: some View {
        ZStack {
            Rectangle().fill(backgroundColor)

            if value != 0 {
                Text("\(value)")
                    .font(.system(size: 26, weight: isGiven ? .bold : .regular))
                    .foregroundColor(textColor)
            }

            Rectangle()
                .stroke(Color.gray.opacity(0.35), lineWidth: 0.5)

            VStack(spacing: 0) {
                if showTop { Color.primary.opacity(0.85).frame(height: 2) }
                Spacer(minLength: 0)
                if showBottom { Color.primary.opacity(0.85).frame(height: 2) }
            }
            HStack(spacing: 0) {
                if showLeft { Color.primary.opacity(0.85).frame(width: 2) }
                Spacer(minLength: 0)
                if showRight { Color.primary.opacity(0.85).frame(width: 2) }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
    }

    private var backgroundColor: Color {
        if isSelected { return Color.yellow.opacity(0.35) }
        if isHighlighted { return Color.blue.opacity(0.12) }
        return Color.clear
    }

    private var textColor: Color {
        if isConflict { return .red }
        return isGiven ? .primary : .blue
    }
}

// MARK: - 新游戏面板
struct NewGameSheet: View {
    @ObservedObject var core: SudokuCore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("随机生成") {
                    ForEach(SudokuDifficulty.allCases, id: \.self) { d in
                        Button {
                            core.newGame(difficulty: d)
                            dismiss()
                        } label: {
                            HStack {
                                Text(d.rawValue)
                                Spacer()
                                Text("挖空 \(d.holeCount) 格")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                Section("内置题目") {
                    ForEach(SudokuCore.presets) { preset in
                        Button {
                            core.loadPreset(preset)
                            dismiss()
                        } label: {
                            HStack {
                                Text(preset.name)
                                Spacer()
                                Text(preset.difficulty.rawValue)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("新游戏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
