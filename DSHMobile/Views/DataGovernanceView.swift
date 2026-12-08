import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 数据血缘与治理中心（UI）
// 接入：在 FeaturesHubView 的「外观与隐私」Section 增加一行 hubRow + .sheet { DataGovernanceView() }。
// 本文件只依赖系统框架与工程既有 Service，不修改任何既有文件。
struct DataGovernanceView: View {
    @State private var snapshots: [DataGovernanceService.Snapshot] = []
    @State private var selectedAsset: DataGovernanceService.Asset?
    @State private var showBackup = false
    @State private var showRestore = false
    @State private var showAuditExport = false
    @State private var auditData = Data()
    @State private var toast = ""

    var body: some View {
        NavigationStack {
            List {
                summarySection

                ForEach(DataGovernanceService.Location.allCases, id: \.self) { location in
                    let rows = snapshots.filter { $0.asset.location == location }
                    if !rows.isEmpty {
                        Section(location.rawValue) {
                            ForEach(rows) { snapshot in
                                AssetRow(snapshot: snapshot) { selectedAsset = snapshot.asset }
                            }
                        }
                    }
                }

                Section("数据出境") {
                    Button("导出脱敏数据清单（审计用）") {
                        auditData = (try? DataGovernanceService.exportAudit()) ?? Data()
                        showAuditExport = true
                    }
                    Button("加密备份向导") { showBackup = true }
                    Button("从加密备份恢复") { showRestore = true }
                    Text("所有操作均在本机完成；不引入任何遥测或云同步。")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                if !toast.isEmpty {
                    Section { Text(toast).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("数据治理")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { refresh() }
            .sheet(item: $selectedAsset) { asset in
                AssetDetailView(asset: asset) { refresh() }
            }
            .sheet(isPresented: $showBackup) { BackupWizardView() }
            .sheet(isPresented: $showRestore) { RestoreWizardView() }
            .fileExporter(isPresented: $showAuditExport,
                          document: GovernanceDocument(data: auditData),
                          contentType: .json,
                          defaultFilename: "DSHMobile-data-lineage.json") { _ in
                toast = "已导出脱敏数据清单"
            }
        }
    }

    private func refresh() {
        snapshots = DataGovernanceService.scan()
    }

    private var summarySection: some View {
        Section("数据地图") {
            HStack(spacing: 8) {
                GovernanceStat(title: "数据资产", value: "\(snapshots.count)", color: .blue)
                GovernanceStat(title: "已落盘", value: "\(snapshots.filter { $0.exists }.count)", color: .green)
                GovernanceStat(title: "高风险", value: "\(snapshots.filter { $0.exists && $0.asset.sensitivity == .high }.count)", color: .red)
            }
            Text("共 \(totalBytesText) 本地数据。点任一项可查看存储位置、读取/写入方与保留策略，并支持单项定向删除。")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var totalBytesText: String {
        let bytes = snapshots.reduce(0) { $0 + $1.byteCount }
        if bytes >= 1_048_576 { return String(format: "%.1f MB", Double(bytes) / 1_048_576) }
        if bytes >= 1024 { return String(format: "%.1f KB", Double(bytes) / 1024) }
        return "\(bytes) B"
    }
}

// MARK: - 汇总卡片

private struct GovernanceStat: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.weight(.semibold)).foregroundStyle(color)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 资产列表行

private struct AssetRow: View {
    let snapshot: DataGovernanceService.Snapshot
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.asset.title).foregroundStyle(.primary)
                    Text("\(snapshot.asset.location.rawValue) · \(snapshot.itemCount) 项 · \(sizeText)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                if snapshot.exists {
                    Text(snapshot.asset.sensitivity.rawValue)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                } else {
                    Text("未存储").font(.caption2).foregroundStyle(.tertiary)
                }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var icon: String {
        switch snapshot.asset.location {
        case .userDefaults: return "tray.full"
        case .keychain: return "key.horizontal"
        case .secureVault: return "lock.doc"
        case .incognitoTemp: return "clock.badge.xmark"
        }
    }

    private var tint: Color {
        switch snapshot.asset.sensitivity {
        case .high: return .red
        case .medium: return .orange
        case .low: return .green
        }
    }

    private var sizeText: String {
        let bytes = snapshot.byteCount
        if bytes >= 1_048_576 { return String(format: "%.1f MB", Double(bytes) / 1_048_576) }
        if bytes >= 1024 { return String(format: "%.1f KB", Double(bytes) / 1024) }
        return "\(bytes) B"
    }
}

// MARK: - 资产详情（血缘 + 定向删除）

private struct AssetDetailView: View {
    let asset: DataGovernanceService.Asset
    let onChanged: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirm = false
    @State private var message = ""
    @State private var previewText = ""

    var body: some View {
        NavigationStack {
            List {
                Section("数据血缘：谁在读 / 谁在写") {
                    ForEach(asset.flows) { flow in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: flow.access.contains("写") ? "pencil.circle" : "eye.circle")
                                .foregroundStyle(flow.access.contains("写") ? .orange : .blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(flow.feature).font(.subheadline)
                                Text("\(flow.access) · 流向：\(flow.target)")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("存储与保留") {
                    detailRow("位置", asset.location.rawValue)
                    detailRow("存储项", asset.storageDetail)
                    detailRow("敏感级别", asset.sensitivity.rawValue)
                    detailRow("保留策略", asset.retention)
                }

                Section("脱敏预览") {
                    Text(previewText.isEmpty ? "无" : previewText)
                        // UIFont 等宽必须用 monospacedSystemFont(ofSize:weight:)
                        .font(Font(UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Section("定向操作") {
                    if asset.isDeletable {
                        Button("删除该数据源（不可恢复）", role: .destructive) {
                            showDeleteConfirm = true
                        }
                    } else {
                        Text("该密钥为加密主密钥，禁止删除；删除会导致所有加密数据不可恢复。")
                            .font(.caption).foregroundStyle(.red)
                    }
                    if !message.isEmpty {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(asset.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                previewText = DataGovernanceService.scan()
                    .first { $0.asset.id == asset.id }?.preview ?? ""
            }
            .confirmationDialog("确认定向删除？", isPresented: $showDeleteConfirm,
                                titleVisibility: .visible) {
                Button("删除（不可恢复）", role: .destructive) {
                    let count = DataGovernanceService.delete(asset)
                    message = "已删除 \(count) 项；建议重启 App 以刷新缓存。"
                    onChanged()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("只删除「\(asset.title)」，不影响其他数据。如需全量清除请使用隐私中心。")
            }
        }
    }

    @ViewBuilder
    private func detailRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(key).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
            Text(value).multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.caption)
    }
}

// MARK: - 加密备份向导

private struct BackupWizardView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("dsh_governance_backup_redacted") private var redacted = true

    @State private var step = 0
    @State private var snapshots: [DataGovernanceService.Snapshot] = []
    @State private var selected: Set<String> = []
    @State private var passphrase = ""
    @State private var confirmPassphrase = ""
    @State private var generated = Data()
    @State private var showExport = false
    @State private var errorMessage = ""
    @State private var showError = false

    var body: some View {
        NavigationStack {
            Form {
                StepIndicator(step: step)

                if step == 0 {
                    selectionStep
                } else if step == 1 {
                    passphraseStep
                } else {
                    doneStep
                }
            }
            .navigationTitle("加密备份向导")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if step > 0 && step < 2 {
                        Button("上一步") { step -= 1 }
                    }
                }
            }
            .onAppear {
                snapshots = DataGovernanceService.scan().filter { $0.exists }
                if selected.isEmpty { selected = Set(snapshots.map(\.id)) }
            }
            .fileExporter(isPresented: $showExport,
                          document: GovernanceDocument(data: generated),
                          contentType: .data,
                          defaultFilename: "DSH-governance-backup.dgv") { _ in
                dismiss()
            }
            .alert("操作失败", isPresented: $showError) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorMessage)
            }
        }
    }

    private var selectionStep: some View {
        Section("1 / 3 选择要备份的数据资产") {
            ForEach(snapshots) { snapshot in
                Toggle(isOn: Binding(
                    get: { selected.contains(snapshot.id) },
                    set: { on in
                        if on { selected.insert(snapshot.id) } else { selected.remove(snapshot.id) }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.asset.title)
                        Text("\(snapshot.asset.location.rawValue) · \(snapshot.itemCount) 项")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            Button("继续") {
                if selected.isEmpty {
                    errorMessage = "请至少选择一项数据资产"
                    showError = true
                } else {
                    step = 1
                }
            }
        }
    }

    private var passphraseStep: some View {
        Section("2 / 3 设置备份密码") {
            SecureField("备份密码（至少 8 位）", text: $passphrase)
            SecureField("再次输入密码", text: $confirmPassphrase)
            Toggle("导出前脱敏（推荐）", isOn: $redacted)
            Text("关闭脱敏后，备份文件将包含会话等原文；密码丢失不可恢复，请妥善保管。钥匙串密钥与加密目录始终只记录元数据。")
                .font(.caption2).foregroundStyle(.secondary)
            Button("生成并导出加密备份") {
                guard passphrase.count >= 8 else {
                    errorMessage = "密码至少 8 位"; showError = true; return
                }
                guard passphrase == confirmPassphrase else {
                    errorMessage = "两次输入的密码不一致"; showError = true; return
                }
                do {
                    let chosen = snapshots.filter { selected.contains($0.id) }
                    generated = try DataGovernanceService.makeBackup(
                        snapshots: chosen, passphrase: passphrase, redacted: redacted)
                    step = 2
                    showExport = true
                } catch {
                    errorMessage = "生成失败：\(error.localizedDescription)"
                    showError = true
                }
            }
        }
    }

    private var doneStep: some View {
        Section("3 / 3 完成") {
            Text("已生成 \(generated.count) 字节加密备份（AES-256-GCM + HKDF-SHA256）。请在系统面板选择保存位置。")
                .font(.caption)
            Button("重新导出") { showExport = true }
            Button("完成") { dismiss() }
        }
    }
}

// MARK: - 恢复向导

private struct RestoreWizardView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var showImporter = false
    @State private var imported = Data()
    @State private var passphrase = ""
    @State private var envelope: DataGovernanceService.BackupEnvelope?
    @State private var report: DataGovernanceService.RestoreReport?
    @State private var errorMessage = ""

    var body: some View {
        NavigationStack {
            List {
                Section("1 / 3 选择备份文件") {
                    Button("选择 .dgv 备份文件") { showImporter = true }
                    Text(imported.isEmpty ? "未选择文件" : "已选择 \(imported.count) 字节")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                if !imported.isEmpty && envelope == nil {
                    Section("2 / 3 解密并预览") {
                        SecureField("备份密码", text: $passphrase)
                        Button("解密") {
                            do {
                                envelope = try DataGovernanceService.openBackup(imported, passphrase: passphrase)
                            } catch {
                                errorMessage = "密码错误或文件损坏：\(error.localizedDescription)"
                            }
                        }
                        if !errorMessage.isEmpty {
                            Text(errorMessage).font(.caption).foregroundStyle(.red)
                        }
                    }
                }

                if let envelope = envelope {
                    Section("备份摘要") {
                        detailRow("创建时间", envelope.createdAt.formatted(date: .abbreviated, time: .shortened))
                        detailRow("是否已脱敏", envelope.redacted ? "是（不可恢复原文）" : "否")
                        detailRow("资产条目", "\(envelope.assets.count)")
                    }
                    Section("包含资产") {
                        ForEach(envelope.assets) { asset in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(asset.title).font(.subheadline)
                                Text("\(asset.reference) · \(asset.kind == "payload" ? "可恢复" : "仅元数据")")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Section("3 / 3 恢复") {
                        Button("恢复到本机") {
                            report = DataGovernanceService.restore(envelope)
                        }
                        Text("恢复范围仅限 UserDefaults 文本项；钥匙串密钥与加密目录请手动迁移。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }

                if let report = report {
                    Section("恢复结果") {
                        Text("已恢复 \(report.restored.count) 项，跳过 \(report.skipped.count) 项。")
                            .font(.caption)
                        ForEach(report.skipped, id: \.self) { item in
                            Text("跳过：\(item)").font(.caption2).foregroundStyle(.secondary)
                        }
                        Button("完成") { dismiss() }
                    }
                }
            }
            .navigationTitle("从备份恢复")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data]) { result in
                guard let url = try? result.get(),
                      url.startAccessingSecurityScopedResource() else { return }
                defer { url.stopAccessingSecurityScopedResource() }
                imported = (try? Data(contentsOf: url)) ?? Data()
                errorMessage = ""
            }
        }
    }

    @ViewBuilder
    private func detailRow(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.caption)
    }
}

// MARK: - 步骤指示

private struct StepIndicator: View {
    let step: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3) { i in
                Capsule()
                    .fill(i <= step ? Color.accentColor : Color.secondary.opacity(0.25))
                    .frame(height: 4)
            }
        }
        .listRowBackground(Color.clear)
    }
}

// MARK: - 导出 / 导入用文件封装（与工程既有 RawDataDocument 不重名）

private struct GovernanceDocument: FileDocument {
    var data: Data

    init(data: Data) { self.data = data }

    static var readableContentTypes: [UTType] { [.data, .json] }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
