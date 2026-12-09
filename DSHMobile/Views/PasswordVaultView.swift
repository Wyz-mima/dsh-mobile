import SwiftUI
import Foundation
import UIKit

// MARK: - 强度等级配色（放在 View 层，Core 只依赖 Foundation/CryptoKit）

extension PVStrengthLevel {
    var pvColor: Color {
        switch self {
        case .veryWeak: return .red
        case .weak: return .orange
        case .medium: return .yellow
        case .strong: return .green
        case .veryStrong: return .teal
        }
    }
}

// MARK: - 入口视图（无参初始化：PasswordVaultView()）

struct PasswordVaultView: View {
    @StateObject private var core = PasswordVaultCore()

    var body: some View {
        TabView {
            NavigationStack {
                PVGeneratorPanel(core: core)
            }
            .tabItem {
                Label("生成", systemImage: "key")
            }

            NavigationStack {
                PVVaultListView(core: core)
            }
            .tabItem {
                Label("密码库", systemImage: "lock")
            }

            NavigationStack {
                PVOverviewView(core: core)
            }
            .tabItem {
                Label("概览", systemImage: "chart.bar")
            }
        }
    }
}

// MARK: - 通用强度条

struct PVStrengthBar: View {
    let result: PVStrengthResult

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("密码强度")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Text(result.level.rawValue)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(result.level.pvColor)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.15))
                    Capsule()
                        .fill(result.level.pvColor)
                        .frame(width: max(8, geo.size.width * CGFloat(result.score) / 100.0))
                }
            }
            .frame(height: 8)
            HStack {
                Text("熵：\(String(format: "%.1f", result.entropy)) bit")
                Spacer()
                Text("评分：\(result.score)/100")
            }
            .font(.caption2)
            .foregroundColor(.secondary)
        }
    }
}

// MARK: - 生成面板

struct PVGeneratorPanel: View {
    @ObservedObject var core: PasswordVaultCore
    @State private var copied = false
    @State private var showSaveSheet = false
    @State private var saveTitle = ""
    @State private var savedMessage = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                generatedCard
                configCard
                issuesCard
            }
            .padding()
        }
        .navigationTitle("密码生成器")
        .sheet(isPresented: $showSaveSheet) {
            saveSheet
        }
    }

    private var generatedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("随机密码")
                .font(.headline)

            HStack {
                Text(core.generatedPassword.isEmpty ? "点击生成按钮" : core.generatedPassword)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(3)
                Button {
                    UIPasteboard.general.string = core.generatedPassword
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("复制密码")
            }

            PVStrengthBar(result: core.strength(of: core.generatedPassword))

            HStack(spacing: 12) {
                Button {
                    core.generatePassword()
                } label: {
                    Label("重新生成", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    saveTitle = ""
                    savedMessage = ""
                    showSaveSheet = true
                } label: {
                    Label("存入密码库", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            if !savedMessage.isEmpty {
                Text(savedMessage)
                    .font(.caption)
                    .foregroundColor(.green)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var configCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("生成规则")
                .font(.headline)

            HStack {
                Text("密码长度")
                Spacer()
                Text("\(core.config.length) 位")
                    .foregroundColor(.secondary)
            }
            Slider(value: lengthBinding, in: 4...64, step: 1)

            Toggle("包含大写字母 (A-Z)", isOn: uppercaseBinding)
            Toggle("包含小写字母 (a-z)", isOn: lowercaseBinding)
            Toggle("包含数字 (0-9)", isOn: numbersBinding)
            Toggle("包含符号 (!@#...)", isOn: symbolsBinding)
            Toggle("排除易混淆字符 (O/0/l/1)", isOn: ambiguousBinding)

            Text("修改规则后点击“重新生成”即可生效。")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var issuesCard: some View {
        let result = core.strength(of: core.generatedPassword)
        return VStack(alignment: .leading, spacing: 8) {
            Text("规则检查")
                .font(.headline)
            if result.issues.isEmpty {
                Label("未发现明显弱点", systemImage: "checkmark.shield")
                    .foregroundColor(.green)
                    .font(.subheadline)
            } else {
                ForEach(result.issues, id: \.self) { issue in
                    Label(issue, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var saveSheet: some View {
        NavigationStack {
            Form {
                Section(header: Text("条目信息")) {
                    TextField("名称（如：邮箱）", text: $saveTitle)
                    TextField("密码", text: .constant(core.generatedPassword))
                        .foregroundColor(.secondary)
                }
                Section {
                    Button("保存到密码库") {
                        core.addEntry(title: saveTitle.isEmpty ? "未命名" : saveTitle,
                                      account: "",
                                      password: core.generatedPassword,
                                      note: "")
                        savedMessage = "已保存到密码库"
                        showSaveSheet = false
                    }
                }
            }
            .navigationTitle("保存密码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") {
                        showSaveSheet = false
                    }
                }
            }
        }
    }

    // MARK: 配置绑定

    private var lengthBinding: Binding<Double> {
        Binding(
            get: { Double(self.core.config.length) },
            set: { newValue in
                self.core.config.length = Int(newValue)
                self.core.saveConfig()
            }
        )
    }

    private var uppercaseBinding: Binding<Bool> {
        Binding(
            get: { self.core.config.useUppercase },
            set: { newValue in
                self.core.config.useUppercase = newValue
                self.core.saveConfig()
            }
        )
    }

    private var lowercaseBinding: Binding<Bool> {
        Binding(
            get: { self.core.config.useLowercase },
            set: { newValue in
                self.core.config.useLowercase = newValue
                self.core.saveConfig()
            }
        )
    }

    private var numbersBinding: Binding<Bool> {
        Binding(
            get: { self.core.config.useNumbers },
            set: { newValue in
                self.core.config.useNumbers = newValue
                self.core.saveConfig()
            }
        )
    }

    private var symbolsBinding: Binding<Bool> {
        Binding(
            get: { self.core.config.useSymbols },
            set: { newValue in
                self.core.config.useSymbols = newValue
                self.core.saveConfig()
            }
        )
    }

    private var ambiguousBinding: Binding<Bool> {
        Binding(
            get: { self.core.config.excludeAmbiguous },
            set: { newValue in
                self.core.config.excludeAmbiguous = newValue
                self.core.saveConfig()
            }
        )
    }
}

// MARK: - 密码库列表

struct PVVaultListView: View {
    @ObservedObject var core: PasswordVaultCore
    @State private var showAddSheet = false

    var body: some View {
        List {
            Section {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("搜索名称 / 账号 / 备注", text: $core.searchText)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
            }

            if core.filteredEntries.isEmpty {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "lock.slash")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text(core.entries.isEmpty ? "密码库为空，点击右上角添加" : "没有匹配的条目")
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                }
            } else {
                Section(header: Text("共 \(core.filteredEntries.count) 条")) {
                    ForEach(core.filteredEntries) { entry in
                        PVEntryRow(core: core, entry: entry)
                    }
                }
            }
        }
        .navigationTitle("密码库")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            PVAddEntrySheet(core: core)
        }
    }
}

// MARK: - 密码库条目行

struct PVEntryRow: View {
    @ObservedObject var core: PasswordVaultCore
    let entry: PVVaultEntry
    @State private var revealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(entry.title.isEmpty ? "未命名" : entry.title)
                    .font(.headline)
                Spacer()
                if core.isDuplicate(entry) {
                    Label("重复", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundColor(.orange)
                }
            }

            if !entry.account.isEmpty {
                Text("账号：\(entry.account)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack {
                Text(revealed ? entry.password : String(repeating: "•", count: min(entry.password.count, 16)))
                    .font(.system(.subheadline, design: .monospaced))
                    .lineLimit(1)
                Spacer()
                Button {
                    revealed.toggle()
                } label: {
                    Image(systemName: revealed ? "eye.slash" : "eye")
                }
                .buttonStyle(.plain)
                Button {
                    UIPasteboard.general.string = entry.password
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.plain)
            }

            PVStrengthBar(result: core.strength(of: entry.password))

            HStack {
                Text("创建：\(entry.createdAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
                Button(role: .destructive) {
                    core.deleteEntry(entry)
                } label: {
                    Label("删除", systemImage: "trash")
                        .font(.caption)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 新增条目表单

struct PVAddEntrySheet: View {
    @ObservedObject var core: PasswordVaultCore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var account = ""
    @State private var password = ""
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("基本信息")) {
                    TextField("名称", text: $title)
                    TextField("账号（可选）", text: $account)
                        .autocapitalization(.none)
                }
                Section(header: Text("密码")) {
                    SecureField("输入密码", text: $password)
                    Button("使用生成的密码") {
                        password = core.generatedPassword
                    }
                    if !password.isEmpty {
                        PVStrengthBar(result: core.strength(of: password))
                    }
                }
                Section(header: Text("备注（可选）")) {
                    TextEditor(text: $note)
                        .frame(minHeight: 60)
                }
            }
            .navigationTitle("新增密码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        core.addEntry(title: title.isEmpty ? "未命名" : title,
                                      account: account,
                                      password: password,
                                      note: note)
                        dismiss()
                    }
                    .disabled(password.isEmpty)
                }
            }
        }
    }
}

// MARK: - 安全概览

struct PVOverviewView: View {
    @ObservedObject var core: PasswordVaultCore

    private var weakEntries: [PVVaultEntry] {
        core.entries.filter { core.isWeak($0) }
    }

    private var duplicateEntries: [PVVaultEntry] {
        core.entries.filter { core.isDuplicate($0) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                scoreCard
                statGrid
                riskSection
            }
            .padding()
        }
        .navigationTitle("安全概览")
    }

    private var scoreCard: some View {
        let overview = core.overview
        return VStack(spacing: 12) {
            Text("整体安全评分")
                .font(.headline)
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 14)
                Circle()
                    .trim(from: 0, to: CGFloat(overview.averageScore) / 100.0)
                    .stroke(overview.overallLevel.pvColor,
                            style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack {
                    Text("\(overview.averageScore)")
                        .font(.system(size: 40, weight: .bold))
                    Text(overview.overallLevel.rawValue)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: 160, height: 160)
            Text(recommendation)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var statGrid: some View {
        let overview = core.overview
        let columns = [GridItem(.flexible()), GridItem(.flexible())]
        return LazyVGrid(columns: columns, spacing: 12) {
            PVStatTile(title: "密码总数", value: "\(overview.total)", color: .blue)
            PVStatTile(title: "弱密码", value: "\(overview.weakCount)", color: .orange)
            PVStatTile(title: "重复使用", value: "\(overview.duplicateCount)", color: .red)
            PVStatTile(title: "平均评分", value: "\(overview.averageScore)", color: .green)
        }
    }

    private var riskSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("风险提示")
                .font(.headline)
            if core.entries.isEmpty {
                Text("暂无条目，先去密码库添加吧。")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            } else if weakEntries.isEmpty && duplicateEntries.isEmpty {
                Label("未发现弱密码或重复使用", systemImage: "checkmark.shield")
                    .foregroundColor(.green)
                    .font(.subheadline)
            } else {
                ForEach(weakEntries) { entry in
                    Label("「\(entry.title)」为弱密码，建议更换", systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundColor(.orange)
                }
                ForEach(duplicateEntries) { entry in
                    Label("「\(entry.title)」与其他条目重复使用", systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundColor(.red)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var recommendation: String {
        let overview = core.overview
        if overview.total == 0 {
            return "还没有密码条目，添加一个开始评估吧。"
        }
        if overview.weakCount > 0 {
            return "存在 \(overview.weakCount) 个弱密码，建议尽快更换。"
        }
        if overview.duplicateCount > 0 {
            return "有 \(overview.duplicateCount) 个条目重复使用密码，建议区分开。"
        }
        return "状态良好，请继续保持每个站点使用独立强密码。"
    }
}

// MARK: - 概览数据卡片

struct PVStatTile: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.title2)
                .bold()
                .foregroundColor(color)
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
