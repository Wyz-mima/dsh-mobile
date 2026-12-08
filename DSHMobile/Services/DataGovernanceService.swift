import Foundation
import CryptoKit

// MARK: - 数据血缘与治理服务
// 独立新增，不修改工程任何既有文件。
// 复用：SensitiveRedactor（脱敏）、KeychainStore / SecureVault（定位存储）、DataPortabilityService（存储键约定）。
// 基线 iOS 17：本文件不使用任何 iOS 26 API，因此不需要 #if compiler(>=6.2) / #available 双保护。
// 全部为无状态 static，调用方在 MainActor 使用；不触碰网络（沿用 NetworkPrivacy「零遥测」策略）。
enum DataGovernanceService {

    // MARK: - 类型

    enum Location: String, CaseIterable, Hashable {
        case userDefaults = "UserDefaults"
        case keychain = "钥匙串"
        case secureVault = "加密目录"
        case incognitoTemp = "无痕临时目录"
    }

    enum Sensitivity: String, Equatable {
        case high = "高"
        case medium = "中"
        case low = "低"
    }

    enum GovernanceError: Error {
        case sealFailed
        case badFormat
    }

    /// 数据处理活动：某项数据被哪个功能读/写、流向何处
    struct Flow: Identifiable {
        let id: String
        let feature: String
        let access: String
        let target: String
        init(id: String, feature: String, access: String, target: String) {
            self.id = id
            self.feature = feature
            self.access = access
            self.target = target
        }
    }

    /// 数据资产元数据（静态目录，描述"数据是什么、谁在用"）
    struct Asset: Identifiable {
        let id: String                 // reference，如 "ud:dsh_sessions"
        let title: String
        let location: Location
        let storageDetail: String
        let sensitivity: Sensitivity
        let retention: String
        let isDeletable: Bool
        let flows: [Flow]

        init(id: String, title: String, location: Location, storageDetail: String,
             sensitivity: Sensitivity, retention: String, isDeletable: Bool, flows: [Flow]) {
            self.id = id
            self.title = title
            self.location = location
            self.storageDetail = storageDetail
            self.sensitivity = sensitivity
            self.retention = retention
            self.isDeletable = isDeletable
            self.flows = flows
        }
    }

    /// 扫描得到的运行时快照（资产 + 实际落盘情况）
    struct Snapshot: Identifiable {
        let asset: Asset
        let exists: Bool
        let byteCount: Int
        let itemCount: Int
        let preview: String
        var id: String { asset.id }

        init(asset: Asset, exists: Bool, byteCount: Int, itemCount: Int, preview: String) {
            self.asset = asset
            self.exists = exists
            self.byteCount = byteCount
            self.itemCount = itemCount
            self.preview = preview
        }
    }

    // MARK: - 脱敏审计导出

    struct AssetExport: Encodable, Identifiable {
        let id: String
        let title: String
        let location: String
        let sensitivity: String
        let exists: Bool
        let byteCount: Int
        let itemCount: Int
        let retention: String
        let consumers: [String]
        let maskedPreview: String

        init(id: String, title: String, location: String, sensitivity: String, exists: Bool,
             byteCount: Int, itemCount: Int, retention: String, consumers: [String], maskedPreview: String) {
            self.id = id
            self.title = title
            self.location = location
            self.sensitivity = sensitivity
            self.exists = exists
            self.byteCount = byteCount
            self.itemCount = itemCount
            self.retention = retention
            self.consumers = consumers
            self.maskedPreview = maskedPreview
        }
    }

    struct AuditExport: Encodable {
        let app: String
        let version: Int
        let exportedAt: Date
        let note: String
        let assets: [AssetExport]

        init(app: String, version: Int, exportedAt: Date, note: String, assets: [AssetExport]) {
            self.app = app
            self.version = version
            self.exportedAt = exportedAt
            self.note = note
            self.assets = assets
        }
    }

    // MARK: - 密码加密备份 / 恢复

    struct BackupAsset: Codable, Identifiable {
        let reference: String
        let title: String
        let kind: String          // "payload"（可恢复原文） / "metadata"（仅元数据）
        let payload: String
        var id: String { reference }

        init(reference: String, title: String, kind: String, payload: String) {
            self.reference = reference
            self.title = title
            self.kind = kind
            self.payload = payload
        }
    }

    struct BackupEnvelope: Codable {
        let magic: String
        let version: Int
        let createdAt: Date
        let redacted: Bool
        let assets: [BackupAsset]

        init(magic: String, version: Int, createdAt: Date, redacted: Bool, assets: [BackupAsset]) {
            self.magic = magic
            self.version = version
            self.createdAt = createdAt
            self.redacted = redacted
            self.assets = assets
        }
    }

    struct RestoreReport {
        let restored: [String]
        let skipped: [String]

        init(restored: [String], skipped: [String]) {
            self.restored = restored
            self.skipped = skipped
        }
    }

    // MARK: - 常量

    private static let backupMagic = "DGV1"
    private static let saltByteCount = 16
    private static let backupInfo = Data("dsh.governance.backup.v1".utf8)
    private static let keychainMasterKeyTag = "dsh.vault.masterkey"

    /// 这些键在 UserDefaults 里以 JSON Data 存储，恢复时必须写回 Data 而非 String，否则 App 读取会失败。
    private static let dataBackedKeys: Set<String> = [
        "dsh_settings", "dsh_sessions", "dsh_queue", "dsh_pending",
        "dsh_memories", "dsh_plugins", "dsh_budget_v1", "dsh_beat"
    ]

    // MARK: - 血缘目录

    private static func flow(_ feature: String, _ access: String, _ target: String = "仅本地") -> Flow {
        Flow(id: "\(feature)|\(access)|\(target)", feature: feature, access: access, target: target)
    }

    /// 覆盖工程现有全部本地持久化位置；flows 描述"谁在读、谁在写、流向哪里"。
    static let catalog: [Asset] = [
        Asset(id: "ud:dsh_settings", title: "主设置与 API 配置", location: .userDefaults,
              storageDetail: "UserDefaults · dsh_settings", sensitivity: .high,
              retention: "直到用户主动修改 / 删除", isDeletable: true,
              flows: [flow("对话配置", "读写"), flow("API 请求鉴权", "读", "用户配置端点"),
                      flow("主题 / 语音 / 本地模型", "读")]),
        Asset(id: "ud:dsh_sessions", title: "会话与消息正文", location: .userDefaults,
              storageDetail: "UserDefaults · dsh_sessions", sensitivity: .high,
              retention: "直到用户删除会话", isDeletable: true,
              flows: [flow("会话列表", "读写"), flow("会话分析 / 用量图表", "读"),
                      flow("会话导出分享", "读", "系统分享面板")]),
        Asset(id: "ud:dsh_memories", title: "长期记忆", location: .userDefaults,
              storageDetail: "UserDefaults · dsh_memories", sensitivity: .high,
              retention: "直到用户删除记忆（无痕模式不写入）", isDeletable: true,
              flows: [flow("记忆服务", "读写"), flow("RAG 检索", "读", "用户配置端点")]),
        Asset(id: "ud:dsh_queue", title: "发送队列", location: .userDefaults,
              storageDetail: "UserDefaults · dsh_queue", sensitivity: .medium,
              retention: "发送成功后清空", isDeletable: true,
              flows: [flow("队列发送", "读写")]),
        Asset(id: "ud:dsh_pending", title: "断点续传标记", location: .userDefaults,
              storageDetail: "UserDefaults · dsh_pending", sensitivity: .medium,
              retention: "任务完成后清除", isDeletable: true,
              flows: [flow("断点续传", "读写")]),
        Asset(id: "ud:dsh_plugins", title: "插件脚本", location: .userDefaults,
              storageDetail: "UserDefaults · dsh_plugins", sensitivity: .medium,
              retention: "直到用户删除插件", isDeletable: true,
              flows: [flow("插件系统", "读写")]),
        Asset(id: "ud:dsh_budget_v1", title: "预算与用量", location: .userDefaults,
              storageDetail: "UserDefaults · dsh_budget_v1", sensitivity: .low,
              retention: "滚动保留", isDeletable: true,
              flows: [flow("预算服务", "读写"), flow("用量图表", "读")]),
        Asset(id: "ud:dsh_beat", title: "保活心跳记录", location: .userDefaults,
              storageDetail: "UserDefaults · dsh_beat", sensitivity: .low,
              retention: "覆盖式保留", isDeletable: true,
              flows: [flow("保活服务", "写")]),
        Asset(id: "ud:dsh_redact", title: "脱敏规则开关", location: .userDefaults,
              storageDetail: "UserDefaults · dsh_redact_enabled / dsh_redact_rules",
              sensitivity: .low, retention: "直到用户修改", isDeletable: true,
              flows: [flow("发送前脱敏", "读")]),
        Asset(id: "ud:dsh_lock", title: "锁屏与防偷看设置", location: .userDefaults,
              storageDetail: "UserDefaults · dsh_idle_timeout / dsh_privacy_shield",
              sensitivity: .low, retention: "直到用户修改", isDeletable: true,
              flows: [flow("闲置锁屏", "读写"), flow("App Switcher 防偷看", "读")]),
        Asset(id: "kc:dsh.apikey.*", title: "API 密钥（钥匙串）", location: .keychain,
              storageDetail: "Keychain · com.dshmobile.keys · dsh.apikey.*",
              sensitivity: .high, retention: "直到用户删除配置", isDeletable: true,
              flows: [flow("API 请求鉴权", "读", "用户配置端点"), flow("加密备份", "读")]),
        Asset(id: "kc:dsh.vault.masterkey", title: "加密主密钥", location: .keychain,
              storageDetail: "Keychain · com.dshmobile.keys · dsh.vault.masterkey",
              sensitivity: .high, retention: "随 App 安装长期保留", isDeletable: false,
              flows: [flow("SecureVault 加解密", "读写")]),
        Asset(id: "vf:DSHSecure", title: "加密文件目录", location: .secureVault,
              storageDetail: "Application Support/DSHSecure", sensitivity: .high,
              retention: "直到用户删除文件", isDeletable: true,
              flows: [flow("SecureVault", "读写"), flow("加密备份", "读")]),
        Asset(id: "tmp:dsh-incognito-*", title: "无痕临时附件", location: .incognitoTemp,
              storageDetail: "tmp/dsh-incognito-*", sensitivity: .high,
              retention: "退出无痕会话即焚", isDeletable: true,
              flows: [flow("无痕会话", "读写")])
    ]

    // MARK: - 扫描

    static func scan() -> [Snapshot] {
        catalog.map { asset in
            switch asset.location {
            case .userDefaults: return scanUserDefaults(asset)
            case .keychain:     return scanKeychain(asset)
            case .secureVault:  return scanVault(asset)
            case .incognitoTemp: return scanIncognito(asset)
            }
        }
    }

    private static func scanUserDefaults(_ asset: Asset) -> Snapshot {
        let key = String(asset.id.dropFirst(3))
        let raw: String?
        var bytes = 0
        if let data = UserDefaults.standard.data(forKey: key) {
            bytes = data.count
            raw = String(data: data, encoding: .utf8) ?? data.base64EncodedString() + "(base64)"
        } else if let text = UserDefaults.standard.string(forKey: key) {
            bytes = text.utf8.count
            raw = text
        } else if let any = UserDefaults.standard.object(forKey: key) {
            let text = String(describing: any)
            bytes = text.utf8.count
            raw = text
        } else {
            raw = nil
        }
        guard let raw = raw else {
            return Snapshot(asset: asset, exists: false, byteCount: 0, itemCount: 0, preview: "未存储")
        }
        var count = 1
        if let data = raw.data(using: .utf8),
           let array = (try? JSONSerialization.jsonObject(with: data)) as? [Any] {
            count = array.count
        } else if let data = raw.data(using: .utf8),
                  let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            count = dict.count
        }
        return Snapshot(asset: asset, exists: true, byteCount: bytes, itemCount: count,
                        preview: String(maskAPIKeyFields(in: raw).prefix(260)))
    }

    private static func scanKeychain(_ asset: Asset) -> Snapshot {
        if asset.id == "kc:dsh.vault.masterkey" {
            let present = KeychainStore.get(keychainMasterKeyTag) != nil
            return Snapshot(asset: asset, exists: present, byteCount: present ? 32 : 0,
                            itemCount: present ? 1 : 0,
                            preview: present ? "32 字节主密钥（不可查看）" : "未存储")
        }
        let accounts = KeychainStore.managedKeyAccounts()
        let bytes = accounts.reduce(0) { $0 + (KeychainStore.get($1)?.utf8.count ?? 0) }
        let names = accounts.map { String($0.dropFirst("dsh.apikey.".count)) }
        return Snapshot(asset: asset, exists: !accounts.isEmpty, byteCount: bytes,
                        itemCount: accounts.count,
                        preview: names.isEmpty ? "未存储" : names.joined(separator: ", "))
    }

    private static func scanVault(_ asset: Asset) -> Snapshot {
        guard let dir = try? SecureVault.directory(),
              let items = try? FileManager.default.contentsOfDirectory(
                  at: dir, includingPropertiesForKeys: [.fileSizeKey]) else {
            return Snapshot(asset: asset, exists: false, byteCount: 0, itemCount: 0, preview: "未存储")
        }
        var bytes = 0
        var names: [String] = []
        for url in items {
            bytes += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            names.append(url.lastPathComponent)
        }
        return Snapshot(asset: asset, exists: !names.isEmpty, byteCount: bytes, itemCount: names.count,
                        preview: names.isEmpty ? "未存储" : names.joined(separator: ", "))
    }

    private static func scanIncognito(_ asset: Asset) -> Snapshot {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
                  at: fm.temporaryDirectory, includingPropertiesForKeys: [.fileSizeKey]) else {
            return Snapshot(asset: asset, exists: false, byteCount: 0, itemCount: 0, preview: "未存储")
        }
        let dirs = items.filter { $0.lastPathComponent.hasPrefix("dsh-incognito-") }
        var bytes = 0
        for dir in dirs {
            guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { continue }
            for case let fileURL as URL in enumerator {
                bytes += (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            }
        }
        return Snapshot(asset: asset, exists: !dirs.isEmpty, byteCount: bytes, itemCount: dirs.count,
                        preview: dirs.isEmpty ? "未存储" : "\(dirs.count) 个临时目录（退出即焚）")
    }

    // MARK: - 脱敏

    /// 先按 JSON 字段名掩码 apiKey，再走通用脱敏（复用已有 SensitiveRedactor）。
    /// 使用 NSRegularExpression.replaceMatches，不使用 NSString.replacementString(for:in:offset:template:)。
    private static func maskAPIKeyFields(in text: String) -> String {
        var output = text
        let pattern = #"("apiKey"\s*:\s*")[^"]*(")"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let mutable = NSMutableString(string: output)
            regex.replaceMatches(in: mutable, options: [],
                                 range: NSRange(location: 0, length: mutable.length),
                                 withTemplate: "$1[已隐藏]$2")
            output = mutable as String
        }
        return SensitiveRedactor.redact(output, enabled: nil).text
    }

    /// 导出脱敏数据清单（仅元数据 + 脱敏预览，不含密钥/原文）
    static func exportAudit() throws -> Data {
        let assets = scan().map { s in
            AssetExport(id: s.asset.id, title: s.asset.title, location: s.asset.location.rawValue,
                        sensitivity: s.asset.sensitivity.rawValue, exists: s.exists,
                        byteCount: s.byteCount, itemCount: s.itemCount, retention: s.asset.retention,
                        consumers: s.asset.flows.map { "\($0.feature)（\($0.access)·\($0.target)）" },
                        maskedPreview: s.preview)
        }
        let document = AuditExport(app: "DSHMobile", version: 1, exportedAt: Date(),
                                   note: "数据血缘清单：仅元数据与脱敏预览，不含任何密钥或原文。",
                                   assets: assets)
        return try JSONEncoder().encode(document)
    }

    // MARK: - 定向删除

    /// 仅删除单个数据源；返回删除项数。主密钥不可删除。
    @discardableResult
    static func delete(_ asset: Asset) -> Int {
        guard asset.isDeletable else { return 0 }
        let fm = FileManager.default
        switch asset.location {
        case .userDefaults:
            let key = String(asset.id.dropFirst(3))
            guard UserDefaults.standard.object(forKey: key) != nil else { return 0 }
            UserDefaults.standard.removeObject(forKey: key)
            return 1
        case .keychain:
            let accounts = KeychainStore.managedKeyAccounts()
            for account in accounts { KeychainStore.delete(account) }
            return accounts.count
        case .secureVault:
            guard let dir = try? SecureVault.directory(),
                  let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return 0 }
            var count = 0
            for url in items where url.isFileURL {
                if (try? fm.removeItem(at: url)) != nil { count += 1 }
            }
            return count
        case .incognitoTemp:
            guard let items = try? fm.contentsOfDirectory(
                      at: fm.temporaryDirectory, includingPropertiesForKeys: nil) else { return 0 }
            var count = 0
            for url in items where url.lastPathComponent.hasPrefix("dsh-incognito-") {
                if (try? fm.removeItem(at: url)) != nil { count += 1 }
            }
            return count
        }
    }

    // MARK: - 加密备份 / 恢复

    /// HKDF-SHA256：salt 为 Data、inputKeyMaterial 为 SymmetricKey（CryptoKit 经验点）。
    private static func deriveKey(passphrase: String, salt: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(passphrase.utf8)),
            salt: salt,
            info: backupInfo,
            outputByteCount: 32
        )
    }

    private static func rawPayload(for asset: Asset) -> String {
        guard case .userDefaults = asset.location else { return "[仅元数据：该存储位置内容不纳入文本备份]" }
        let key = String(asset.id.dropFirst(3))
        if let data = UserDefaults.standard.data(forKey: key) {
            return String(data: data, encoding: .utf8) ?? data.base64EncodedString()
        }
        if let text = UserDefaults.standard.string(forKey: key) { return text }
        if let any = UserDefaults.standard.object(forKey: key) { return String(describing: any) }
        return ""
    }

    /// 生成文件：magic "DGV1"(4B) + salt(16B) + AES-256-GCM combined box
    static func makeBackup(snapshots: [Snapshot], passphrase: String, redacted: Bool) throws -> Data {
        var backupAssets: [BackupAsset] = []
        for snapshot in snapshots where snapshot.exists {
            let isPayload: Bool
            if case .userDefaults = snapshot.asset.location { isPayload = true } else { isPayload = false }
            let payload: String
            if isPayload {
                let raw = rawPayload(for: snapshot.asset)
                payload = redacted ? maskAPIKeyFields(in: raw) : raw
            } else {
                payload = "存在=\(snapshot.exists)，条目=\(snapshot.itemCount)，字节=\(snapshot.byteCount)"
            }
            backupAssets.append(BackupAsset(reference: snapshot.asset.id,
                                            title: snapshot.asset.title,
                                            kind: isPayload ? "payload" : "metadata",
                                            payload: payload))
        }
        let envelope = BackupEnvelope(magic: backupMagic, version: 1, createdAt: Date(),
                                      redacted: redacted, assets: backupAssets)
        let plain = try JSONEncoder().encode(envelope)
        // SymmetricKey 没有 rawRepresentation，必须用 withUnsafeBytes 取原始字节。
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let key: SymmetricKey = deriveKey(passphrase: passphrase, salt: salt)
        let box = try AES.GCM.seal(plain, using: key)
        guard let combined = box.combined else { throw GovernanceError.sealFailed }
        var output = Data(backupMagic.utf8)
        output.append(salt)
        output.append(combined)
        return output
    }

    static func openBackup(_ data: Data, passphrase: String) throws -> BackupEnvelope {
        let headerLength = backupMagic.utf8.count + saltByteCount
        guard data.count > headerLength,
              String(data: data.prefix(backupMagic.utf8.count), encoding: .utf8) == backupMagic else {
            throw GovernanceError.badFormat
        }
        let salt = data.subdata(in: backupMagic.utf8.count..<headerLength)
        let combined = data.subdata(in: headerLength..<data.count)
        let key: SymmetricKey = deriveKey(passphrase: passphrase, salt: salt)
        let box = try AES.GCM.SealedBox(combined: combined)
        let plain = try AES.GCM.open(box, using: key)
        return try JSONDecoder().decode(BackupEnvelope.self, from: plain)
    }

    /// 恢复范围刻意限定为 UserDefaults 文本/JSON 项；钥匙串与加密目录仅提示手动迁移。
    @discardableResult
    static func restore(_ envelope: BackupEnvelope, only ids: Set<String>? = nil) -> RestoreReport {
        var restored: [String] = []
        var skipped: [String] = []
        for asset in envelope.assets {
            if let ids = ids, !ids.contains(asset.reference) { continue }
            guard asset.kind == "payload", asset.reference.hasPrefix("ud:") else {
                skipped.append(asset.reference + "（该位置需手动迁移）")
                continue
            }
            guard !envelope.redacted else {
                skipped.append(asset.reference + "（脱敏备份不含原文）")
                continue
            }
            let key = String(asset.reference.dropFirst(3))
            if dataBackedKeys.contains(key), let data = asset.payload.data(using: .utf8) {
                UserDefaults.standard.set(data, forKey: key)
            } else {
                UserDefaults.standard.set(asset.payload, forKey: key)
            }
            restored.append(asset.reference)
        }
        return RestoreReport(restored: restored, skipped: skipped)
    }
}
