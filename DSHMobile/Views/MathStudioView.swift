import SwiftUI

/// 科学计算与单位换算主界面，可无参初始化：MathStudioView()
struct MathStudioView: View {
    @StateObject private var core = MathStudioCore()

    private let calculatorKeys: [[String]] = [
        ["sin", "cos", "tan", "log"],
        ["sqrt", "abs", "ans", "ln"],
        ["(", ")", "^", "/"],
        ["7", "8", "9", "*"],
        ["4", "5", "6", "-"],
        ["1", "2", "3", "+"],
        ["0", ".", "C", "⌫"]
    ]

    var body: some View {
        NavigationStack {
            TabView {
                calculatorTab
                    .tabItem {
                        Label("计算", systemImage: "number")
                    }
                converterTab
                    .tabItem {
                        Label("换算", systemImage: "arrow.left.arrow.right")
                    }
                historyTab
                    .tabItem {
                        Label("历史", systemImage: "clock.arrow.circlepath")
                    }
            }
            .navigationTitle("科学计算")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - 计算器

    private var calculatorTab: some View {
        ScrollView {
            VStack(spacing: 16) {
                displayPanel
                keypad
            }
            .padding()
        }
    }

    private var displayPanel: some View {
        VStack(alignment: .trailing, spacing: 8) {
            Text(core.expression.isEmpty ? "请输入表达式" : core.expression)
                .font(.system(size: 20))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .lineLimit(2)
                .minimumScaleFactor(0.5)

            if let error = core.errorMessage {
                Text(error)
                    .font(.system(size: 14))
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            Text(core.result)
                .font(.system(size: 42, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
        }
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .trailing)
        .padding()
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(16)
    }

    private var keypad: some View {
        VStack(spacing: 10) {
            ForEach(calculatorKeys.indices, id: \.self) { rowIndex in
                HStack(spacing: 10) {
                    ForEach(calculatorKeys[rowIndex].indices, id: \.self) { columnIndex in
                        let key = calculatorKeys[rowIndex][columnIndex]
                        Button {
                            press(key)
                        } label: {
                            Text(key)
                                .font(.system(size: 18, weight: .medium))
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(buttonColor(for: key))
                                .foregroundColor(buttonTextColor(for: key))
                                .cornerRadius(12)
                        }
                    }
                }
            }

            Button {
                press("=")
            } label: {
                Text("=")
                    .font(.system(size: 22, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(12)
            }
        }
    }

    private func press(_ key: String) {
        switch key {
        case "C":
            core.clear()
        case "⌫":
            core.backspace()
        case "=":
            core.evaluate()
        case "sin", "cos", "tan", "log", "sqrt", "abs", "ln":
            core.appendToExpression(key + "(")
        case "ans":
            core.appendToExpression("ans")
        default:
            core.appendToExpression(key)
        }
    }

    private func buttonColor(for key: String) -> Color {
        switch key {
        case "C", "⌫":
            return Color.orange.opacity(0.18)
        case "sin", "cos", "tan", "log", "sqrt", "abs", "ln", "ans":
            return Color.teal.opacity(0.18)
        case "(", ")", "^", "/", "*", "-", "+":
            return Color.blue.opacity(0.12)
        default:
            return Color.secondary.opacity(0.12)
        }
    }

    private func buttonTextColor(for key: String) -> Color {
        switch key {
        case "C", "⌫":
            return .orange
        case "sin", "cos", "tan", "log", "sqrt", "abs", "ln", "ans":
            return .teal
        case "(", ")", "^", "/", "*", "-", "+":
            return .blue
        default:
            return .primary
        }
    }

    // MARK: - 单位换算

    private var converterTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("选择类别")
                    .font(.headline)
                Picker("类别", selection: $core.selectedCategory) {
                    ForEach(MathStudioUnitCategory.allCases) { category in
                        Text(category.rawValue).tag(category)
                    }
                }
                .pickerStyle(.segmented)

                Text("输入数值")
                    .font(.headline)
                HStack(spacing: 12) {
                    TextField("请输入数值", text: $core.conversionInput)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.decimalPad)
                    Picker("源单位", selection: $core.inputUnitIndex) {
                        ForEach(core.currentUnits.indices, id: \.self) { index in
                            Text(core.currentUnits[index].name).tag(index)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(minWidth: 110)
                }

                HStack {
                    Spacer()
                    Button {
                        core.swapUnits()
                    } label: {
                        Label("交换单位", systemImage: "arrow.up.arrow.down")
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                }

                Text("换算结果")
                    .font(.headline)
                HStack(spacing: 12) {
                    Text(core.convertedValueText)
                        .font(.system(size: 28, weight: .semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Picker("目标单位", selection: $core.outputUnitIndex) {
                        ForEach(core.currentUnits.indices, id: \.self) { index in
                            Text(core.currentUnits[index].name).tag(index)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(minWidth: 110)
                }
                .padding()
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(12)

                Text("温度以摄氏度为基准，支持负数与小数输入。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding()
        }
    }

    // MARK: - 历史记录

    private var historyTab: some View {
        List {
            if core.history.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)
                    Text("暂无计算记录")
                        .foregroundColor(.secondary)
                    Text("完成一次计算后会自动保存在这里")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            } else {
                ForEach(core.history) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.expression)
                            .font(.body)
                        HStack {
                            Text("= " + item.result)
                                .font(.headline)
                                .foregroundColor(.blue)
                            Spacer()
                            Text(formatDate(item.timestamp))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { indexSet in
                    core.removeHistory(at: indexSet)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("清空") {
                    core.clearHistory()
                }
                .disabled(core.history.isEmpty)
            }
        }
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
