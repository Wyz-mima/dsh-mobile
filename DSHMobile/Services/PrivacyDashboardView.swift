import SwiftUI
import UniformTypeIdentifiers

// MARK: - 隐私中心（统一入口）
// 低耦合：不依赖 ChatViewModel 环境变量，直接读各 Service 单例；
// 接入只需在 SettingsView 增加一个 Button + .sheet，或在 ContentView 工具栏挂一个按钮。
struct PrivacyDashboardView: View {
    @ObservedObject private var incognito = IncognitoService.shared
    @ObservedObject private var idle = IdleLockService.shared

    @AppStorage("dsh_redact_enabled") private var redactEnabled = true
    @AppStorage("dsh_redact_rules") private var ruleIDs = "phone,email,idcard,apikey"
    @AppStorage("dsh_privacy_shield") private var shieldEnabled = true
    @AppStorage("dsh_incognito_no_memory") private var blockMemoryInIncognito = true

    @State private var passphrase = ""
    @State private var exportData = Data()
    @State private var showExport = false
    @State private var showImport = false
    @State private var showEraseConfirm = false
    @State private var toast = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("无痕会话（退出即焚）") {
                    Toggle("无痕模式", isOn: Binding(
                        get: { incognito.isIncognito },
                        set: { on in if on { incognito.begin() } else { incognito.end() } }
                    ))
                    Toggle("无痕时禁用长期记忆 / RAG", isOn: $blockMemoryInIncognito)
                    Button("立即焚毁当前无痕数据", role: .destructive) {
                        let n = incognito.burn()
                        toast = "已清除 \(n) 条内存消息，累计焚毁 \(incognito.burnCount) 次"
                    }
                    Text("无痕消息只留在内存；附件写入系统临时目录，焚毁时一并删除。不写入会话、记忆或备份。")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Section("发送前脱敏") {
                    Toggle("启用敏感信息打码", isOn: $redactEnabled)
                    ForEach(SensitiveRedactor.rules) { rule in
                        Toggle(rule.label, isOn: Binding(
                            get: { isRuleOn(rule.id) },
                            set: { _ in toggleRule(rule.id) }
                        ))
                    }
                    Button("预览打码效果") {
                        let sample = "13812345678 / me@example.com / 110101199003071234 / sk-abcdefghijklmnopqrst"
                        toast = SensitiveRedactor.redact(sample, enabled: enabledRuleSet).text
                    }
                }

                Section("锁屏与快照") {
                    Picker("前台闲置锁定", selection: $idle.idleTimeoutMinutes) {
                        Text("关闭").tag(0)
                        Text("1 分钟").tag(1)
                        Text("5 分钟").tag(5)
                        Text("15 分钟").tag(15)
                    }
                    Toggle("后台模糊快照（防 App Switcher）", isOn: $shieldEnabled)
                    Text("启用后需在 ContentView 根节点加 .privacyShield(enabled:)。")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Section("API Key 与加密备份") {
                    SecureField("备份密码（自行保管，丢失不可恢复）", text: $passphrase)
                    Button("迁移明文 Key 到钥匙串") {
                        toast = "已迁移 \(SecureConfigStore.migratePlaintextKeys()) 项到钥匙串"
                    }
                    Button("加密导出 API 配置") {
                        guard !passphrase.isEmpty else { toast = "请先填写备份密码"; return }
                        do {
                            exportData = try SecureConfigStore.encryptedArchive(passphrase: passphrase)
                            showExport = true
                        } catch { toast = "导出失败：\(error.localizedDescription)" }
                    }
                    Button("导入加密配置") { showImport = true }
                    Text("归档内不含明文 Key；解密用 AES-256-GCM + HKDF-SHA256。")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Section("全部数据") {
                    Button("导出全部数据（JSON·已掩码）") {
                        exportData = (try? DataPortabilityService.exportJSON()) ?? Data()
                        showExport = true
                    }
                    Button("一键清除所有本地数据", role: .destructive) { showEraseConfirm = true }
                }

                if !toast.isEmpty {
                    Section { Text(toast).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                }
            }
            .navigationTitle("隐私中心")
            .onAppear { idle.start() }
            .onDisappear { idle.stop() }
            .fileExporter(isPresented: $showExport, document: RawDataDocument(data: exportData),
                          contentType: .json, defaultFilename: "DSHMobile-privacy-export.json") { _ in }
            .fileImporter(isPresented: $showImport, allowedContentTypes: [.json]) { result in
                guard let url = try? result.get(), url.startAccessingSecurityScopedResource() else { return }
                defer { url.stopAccessingSecurityScopedResource() }
                guard let data = try? Data(contentsOf: url) else { return }
                do {
                    let archive = try SecureConfigStore.importEncrypted(data, passphrase: passphrase)
                    let restored = SecureConfigStore.applyArchive(archive)
                    SecureConfigStore.mergeArchiveIntoSettings(archive)
                    toast = "导入 \(archive.entries.count) 项配置，恢复 \(restored) 个密钥（重启后生效）"
                } catch {
                    toast = "导入失败：密码错误或文件损坏"
                }
            }
            .confirmationDialog("确认清除全部本地数据？", isPresented: $showEraseConfirm, titleVisibility: .visible) {
                Button("清除（不可恢复）", role: .destructive) {
                    let n = DataPortabilityService.eraseAll()
                    toast = "已清除 \(n) 项，请立即重启 App"
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("包含会话、记忆、插件、预算、锁屏设置与钥匙串密钥。建议先导出备份。")
            }
        }
    }

    private var enabledRuleSet: Set<String> {
        Set(ruleIDs.split(separator: ",").map(String.init))
    }

    private func isRuleOn(_ id: String) -> Bool { enabledRuleSet.contains(id) }

    private func toggleRule(_ id: String) {
        var set = enabledRuleSet
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        ruleIDs = SensitiveRedactor.rules.map(\.id).filter { set.contains($0) }.joined(separator: ",")
    }
}

// MARK: - 导出用文件封装
struct RawDataDocument: FileDocument {
    var data: Data
    init(data: Data) { self.data = data }

    static var readableContentTypes: [UTType] { [.json] }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
