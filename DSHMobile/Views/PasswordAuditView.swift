import Foundation
import SwiftUI
import UIKit

// MARK: - 颜色工具

/// 自包含的十六进制颜色初始化，避免依赖工程内自定义类型。
extension Color {
    init(pa_hex: String) {
        let cleaned = pa_hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

// MARK: - 主视图

/// 密码强度审计工具箱入口，可无参初始化：PasswordAuditView()。
struct PasswordAuditView: View {
    @StateObject private var core = PasswordAuditCore()
    @State private var section: Int = 0
    @State private var singleInput: String = ""
    @State private var batchInput: String = ""
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                sectionPicker
                content
            }
            .navigationTitle("密码强度审计")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showClearConfirm = true
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
            .alert("清空数据", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    core.clearSensitiveData()
                    singleInput = ""
                    batchInput = ""
                }
            } message: {
                Text("将清除内存中的审计结果与已生成的密码，此操作不可撤销。")
            }
        }
    }

    // MARK: 分栏

    private var sectionPicker: some View {
        Picker("功能", selection: $section) {
            Text("评估").tag(0)
            Text("生成").tag(1)
            Text("短语").tag(2)
            Text("批量").tag(3)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    /// 每个面板都是独立的计算属性，避免巨型 body 触发类型检查超时。
    @ViewBuilder
    private var content: some View {
        ScrollView {
            switch section {
            case 0:
                auditPanel
            case 1:
                generatorPanel
            case 2:
                passphrasePanel
            default:
                batchPanel
            }
        }
    }

    // MARK: 单条评估

    private var auditPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("密码强度评估").font(.headline)
                SecureField("输入密码（仅内存计算，不保存）", text: $singleInput)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    _ = core.evaluate(password: singleInput)
                    singleInput = ""
                } label: {
                    Label("开始评估", systemImage: "checkmark.shield")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(singleInput.isEmpty)
            }

            if let result = core.lastResult {
                resultCard(result)
            } else {
                placeholder(text: "输入密码后点击“开始评估”，即可查看评分、熵值与弱项。")
            }
        }
        .padding()
    }

    private func resultCard(_ result: PasswordAuditResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("综合评分").font(.subheadline)
                Spacer()
                Text("\(result.score) / 100")
                    .font(.title2.bold())
                    .foregroundStyle(Color(pa_hex: result.level.colorHex))
            }
            ProgressView(value: Float(result.score), total: 100)
                .tint(Color(pa_hex: result.level.colorHex))
            HStack(spacing: 8) {
                Label(result.level.displayName, systemImage: "shield.fill")
                Spacer(minLength: 0)
                Text("长度 \(result.length) 位 · 字符集 \(result.charsetSize)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.semibold))
            HStack {
                Text("熵值估算").font(.caption)
                Spacer(minLength: 0)
                Text(String(format: "%.1f bits", result.entropyBits))
                    .font(.caption.monospacedDigit())
            }
            Divider()
            Text("字符类别：\(result.categoryCount) 类")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(result.issues) { issue in
                issueRow(issue)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
    }

    private func issueRow(_ issue: PasswordAuditIssue) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: issue.isCritical ? "xmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(issue.isCritical ? Color.red : Color.orange)
                .imageScale(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.title)
                    .font(.caption.weight(.semibold))
                Text(issue.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: 密码生成器

    private var generatorPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("字符类型").font(.headline)
                Toggle("小写字母 a-z", isOn: $core.includeLowercase)
                Toggle("大写字母 A-Z", isOn: $core.includeUppercase)
                Toggle("数字 0-9", isOn: $core.includeDigit)
                Toggle("符号 !@#$…", isOn: $core.includeSymbol)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("密码长度").font(.subheadline)
                    Spacer(minLength: 0)
                    Text("\(core.passwordLength) 位")
                        .font(.subheadline.monospacedDigit())
                }
                // 使用 Double 绑定，避免 Int 版 Slider 重载歧义。
                Slider(value: Binding(
                    get: { return Double(core.passwordLength) },
                    set: { core.passwordLength = Int($0) }
                ), in: 4...64, step: 1)
            }

            Stepper("生成数量：\(core.generateCount)", value: $core.generateCount, in: 1...20)

            Button {
                core.generatePasswords()
            } label: {
                Label("生成密码", systemImage: "dice")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            if core.generatedPasswords.isEmpty {
                placeholder(text: "勾选字符类型后点击生成，结果仅保存在内存中，可点击复制。")
            } else {
                HStack {
                    Text("生成结果").font(.headline)
                    Spacer(minLength: 0)
                    Button("复制全部") {
                        core.copyAllPasswords()
                    }
                    .font(.caption)
                }
                ForEach(Array(core.generatedPasswords.enumerated()), id: \.offset) { item in
                    generatedRow(index: item.offset + 1, value: item.element)
                }
            }
        }
        .padding()
    }

    private func generatedRow(index: Int, value: String) -> some View {
        HStack(spacing: 8) {
            Text("\(index).")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            Button {
                core.copyToPasteboard(value)
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemBackground)))
    }

    // MARK: 口令短语

    private var passphrasePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("从内置词库随机组合 4-6 个单词，长度充足且便于记忆。")
                .font(.caption)
                .foregroundStyle(.secondary)

            Stepper("单词数量：\(core.wordCount)", value: $core.wordCount, in: 4...6)

            Button {
                core.generatePassphrases()
            } label: {
                Label("生成口令短语", systemImage: "text.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            if core.passphrases.isEmpty {
                placeholder(text: "点击生成后，可逐条复制口令短语。")
            } else {
                HStack {
                    Text("生成结果").font(.headline)
                    Spacer(minLength: 0)
                    Button("复制全部") {
                        core.copyAllPassphrases()
                    }
                    .font(.caption)
                }
                ForEach(Array(core.passphrases.enumerated()), id: \.offset) { item in
                    generatedRow(index: item.offset + 1, value: item.element)
                }
            }
        }
        .padding()
    }

    // MARK: 批量审计

    private var batchPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("每行输入一个密码，逐条评分并标出弱项；明文只在内存中短暂存在。")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextEditor(text: $batchInput)
                .frame(height: 130)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                )

            Button {
                core.auditBatch(batchInput)
                batchInput = ""
            } label: {
                Label("批量审计", systemImage: "list.bullet.rectangle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(batchInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if core.batchItems.isEmpty {
                placeholder(text: "暂无批量结果。输入多行密码后点击“批量审计”。")
            } else {
                distributionCard
                ForEach(core.batchItems) { item in
                    batchRow(item)
                }
            }
        }
        .padding()
    }

    private var distributionCard: some View {
        let distribution = core.distribution()
        return VStack(alignment: .leading, spacing: 8) {
            Text("分布统计").font(.headline)
            HStack(spacing: 8) {
                statCell(title: "总数", value: "\(distribution.total)")
                statCell(title: "弱口令", value: "\(distribution.weakCount)")
                statCell(title: "平均分", value: "\(distribution.averageScore)")
            }
            ForEach(PasswordAuditLevel.allCases) { level in
                let count = distribution.counts[level, default: 0]
                HStack(spacing: 8) {
                    Text(level.displayName)
                        .font(.caption)
                        .frame(width: 40, alignment: .leading)
                    ProgressView(value: distribution.total == 0 ? 0 : Float(count) / Float(distribution.total))
                        .tint(Color(pa_hex: level.colorHex))
                    Text("\(count)")
                        .font(.caption.monospacedDigit())
                        .frame(width: 24, alignment: .trailing)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
    }

    private func statCell(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.bold())
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(.tertiarySystemBackground)))
    }

    private func batchRow(_ item: PasswordAuditBatchItem) -> some View {
        let result = item.result
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("#\(item.index)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(item.maskedPreview)
                    .font(.caption.monospacedDigit())
                Spacer(minLength: 0)
                Text("\(result.score) 分")
                    .font(.subheadline.bold())
                    .foregroundStyle(Color(pa_hex: result.level.colorHex))
            }
            HStack(spacing: 8) {
                Label(result.level.displayName, systemImage: "shield")
                    .font(.caption2)
                    .foregroundStyle(Color(pa_hex: result.level.colorHex))
                Text("熵 \(String(format: "%.1f", result.entropyBits)) bits")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if !result.issues.isEmpty {
                Text(result.issues.map { $0.title }.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.secondarySystemBackground)))
    }

    // MARK: 通用占位

    private func placeholder(text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "lock.shield")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 160)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
    }
}
