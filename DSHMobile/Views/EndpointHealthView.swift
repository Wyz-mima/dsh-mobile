import SwiftUI
#if compiler(>=6.2)
import FoundationModels   // iOS 26 框架：仅在 Swift 6.2+ 编译器下引入
#endif

// MARK: - 模型健康诊断 / 界面
// 接入方式见 README.md。所有子视图保持小而独立，便于替换与复用。

struct EndpointHealthView: View {
    @EnvironmentObject private var vm: ChatViewModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var health = EndpointHealthService()
    @State private var detailTarget: ProbeTarget?
    @State private var showSettings = false

    private var targets: [ProbeTarget] { health.targets(from: vm.settings) }

    var body: some View {
        NavigationStack {
            List {
                HealthOverviewSection(health: health, reachability: health.reachability,
                                      targets: targets)
                FailoverSection(health: health, targets: targets)

                Section("端点状态") {
                    if targets.isEmpty {
                        Text("还没有可诊断的端点。请先在「设置 / 能力 / 本地大模型」中配置 API 或模型。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(targets) { target in
                        EndpointHealthRow(target: target, record: health.record(for: target.id))
                            .contentShape(Rectangle())
                            .onTapGesture { detailTarget = target }
                    }
                }

                SystemModelHealthRow()

                Section {
                    Button { showSettings = true } label: {
                        Label("探测策略设置", systemImage: "slider.horizontal.3")
                    }
                    Button(role: .destructive) { health.clearHistory() } label: {
                        Label("清除全部探测记录", systemImage: "trash")
                    }
                    Text("探针仅发送一个轻量 GET \(health.settings.probePath) 请求验证连通性与鉴权，不生成内容、不产生 token 费用。API Key 只发往你配置的域名；记录只存本机。离线时保留上次结果。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("模型健康诊断")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("完成") { vm.saveCfg(); dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await health.probeAll(targets) }
                    } label: {
                        if health.isProbing {
                            ProgressView()
                        } else {
                            Image(systemName: "waveform.path.ecg")
                        }
                    }
                    .disabled(health.isProbing || targets.isEmpty)
                    .accessibilityLabel("全部探测")
                }
            }
            .sheet(item: $detailTarget) { target in
                EndpointDetailView(target: target, health: health)
            }
            .sheet(isPresented: $showSettings) {
                ProbeSettingsView(settings: health.settings) { newSettings in
                    health.settings = newSettings
                }
            }
        }
    }
}

// MARK: - 总览（网络状态 + 关键指标）

struct HealthOverviewSection: View {
    @ObservedObject var health: EndpointHealthService
    @ObservedObject var reachability: NetworkReachability
    let targets: [ProbeTarget]

    var body: some View {
        Section("总览") {
            HStack(spacing: 10) {
                HealthStatTile(title: "健康", value: "\(healthyCount)/\(targets.count)", color: .green)
                HealthStatTile(title: "异常", value: "\(abnormalCount)", color: .red)
                HealthStatTile(title: "平均延迟", value: averageText, color: .orange)
            }
            HStack(spacing: 6) {
                Image(systemName: reachability.isConnected ? "wifi" : "wifi.slash")
                    .foregroundStyle(reachability.isConnected ? .green : .orange)
                Text(reachability.isConnected
                     ? "网络：\(reachability.interfaceText)"
                     : "当前离线 · 展示上次结果")
                    .font(.caption)
                Spacer()
                if let last = health.snapshot.lastSweep {
                    Text(Self.timeFormatter.string(from: last))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var healthyCount: Int {
        targets.filter { health.record(for: $0.id)?.level == .healthy }.count
    }

    private var abnormalCount: Int {
        targets.filter { health.record(for: $0.id)?.level == .unhealthy }.count
    }

    private var averageText: String {
        let values = targets.compactMap { health.record(for: $0.id)?.lastLatencyMs }
            .filter { $0 > 0 }
        guard !values.isEmpty else { return "—" }
        return "\(values.reduce(0, +) / values.count) ms"
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()
}

struct HealthStatTile: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 3) {
            // 等宽字体用系统 design，不指定具体字体名。
            Text(value)
                .font(.system(.headline, design: .monospaced))
                .foregroundStyle(color)
                .lineLimit(1)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - 故障转移排序

struct FailoverSection: View {
    @ObservedObject var health: EndpointHealthService
    let targets: [ProbeTarget]

    var body: some View {
        Section("故障转移") {
            Toggle("自动故障转移排序", isOn: Binding(
                get: { health.settings.autoFailover },
                set: { enabled in
                    var s = health.settings
                    s.autoFailover = enabled
                    health.settings = s
                }
            ))
            if health.settings.autoFailover {
                ForEach(health.failoverOrder(for: targets)) { entry in
                    FailoverRow(entry: entry)
                }
            }
            Text("排序规则：状态等级 > 健康分 > 最近延迟；连续失败达到阈值的端点自动降到末尾。该顺序是建议值，调用方可据此选择备用端点。")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct FailoverRow: View {
    let entry: FailoverEntry

    var body: some View {
        HStack(spacing: 8) {
            Text("\(entry.rank)")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 16, alignment: .trailing)
            StatusLight(level: entry.level)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.caption).lineLimit(1)
                Text(entry.reason).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if entry.latencyMs > 0 {
                Text("\(entry.latencyMs) ms")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - 状态灯

struct StatusLight: View {
    let level: HealthLevel

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.18)).frame(width: 20, height: 20)
            Circle().fill(color).frame(width: 10, height: 10)
        }
        .accessibilityLabel(level.label)
    }

    private var color: Color {
        switch level {
        case .healthy:   return .green
        case .degraded:  return .orange
        case .unhealthy: return .red
        case .unknown:   return .gray
        case .disabled:  return .secondary
        }
    }
}

// MARK: - 端点行

struct EndpointHealthRow: View {
    let target: ProbeTarget
    let record: HealthRecord?

    var body: some View {
        HStack(spacing: 10) {
            StatusLight(level: record?.level ?? .unknown)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(target.name).font(.subheadline).fontWeight(.medium)
                    if target.source == .localModel {
                        Text("本地").font(.caption2).foregroundStyle(.teal)
                    }
                }
                Text(target.baseURL)
                    .font(.caption2).foregroundStyle(.blue).lineLimit(1)
                if let record {
                    Text("可用 \(record.availabilityText) · \(record.lastLatencyMs > 0 ? "\(record.lastLatencyMs) ms" : "—")")
                        .font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("尚未探测").font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
    }
}

// MARK: - 端点详情

struct EndpointDetailView: View {
    let target: ProbeTarget
    @ObservedObject var health: EndpointHealthService
    @Environment(\.dismiss) private var dismiss

    private var record: HealthRecord? { health.record(for: target.id) }

    var body: some View {
        NavigationStack {
            List {
                Section("端点") {
                    LabeledContent("名称", value: target.name)
                    LabeledContent("探针地址", value: target.resolvedURL)
                    LabeledContent("模型 / 类型", value: target.detail.isEmpty ? "—" : target.detail)
                }
                Section("健康") {
                    HStack(spacing: 8) {
                        StatusLight(level: record?.level ?? .unknown)
                        Text(record?.level.label ?? "未探测").font(.subheadline)
                        Spacer()
                        Text("\(record?.score ?? 0)/100")
                            .font(.system(.subheadline, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("可用性", value: record?.availabilityText ?? "—")
                    LabeledContent("平均 / 最近延迟", value: latencyText)
                    LabeledContent("最近状态码", value: statusText)
                    LabeledContent("连续失败", value: "\(record?.consecutiveFailures ?? 0) 次")
                    if let error = record?.lastError, !error.isEmpty {
                        Text(error).font(.caption2).foregroundStyle(.red)
                    }
                }
                Section("最近探测（\(record?.history.count ?? 0) 次）") {
                    LatencyHistoryChart(results: record?.history ?? [])
                }
                Section {
                    Button { Task { await health.probe(target) } } label: {
                        Label("立即重测", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(health.isProbing)
                    Button(role: .destructive) { health.clearHistory(for: target.id) } label: {
                        Label("清除该端点记录", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("端点详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var latencyText: String {
        guard let r = record else { return "—" }
        return "\(r.avgLatencyMs) / \(r.lastLatencyMs) ms"
    }

    private var statusText: String {
        guard let r = record, r.totalProbes > 0 else { return "—" }
        return r.lastStatusCode == 0 ? "无响应" : "\(r.lastStatusCode)"
    }
}

// MARK: - 延迟趋势（纯 SwiftUI 绘制，不依赖图表框架）

struct LatencyHistoryChart: View {
    let results: [ProbeResult]

    var body: some View {
        if results.isEmpty {
            Text("暂无探测记录").font(.caption).foregroundStyle(.secondary)
        } else {
            let maxValue = max(1, results.map { $0.latencyMs }.max() ?? 1)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(results) { result in
                    Rectangle()
                        .fill(result.success ? Color.blue : Color.red)
                        .frame(width: 10,
                               height: max(3, CGFloat(result.latencyMs) / CGFloat(maxValue) * 56))
                        .cornerRadius(2)
                }
            }
            .frame(height: 64, alignment: .bottom)
            Text("蓝=成功，红=失败；柱高为本次延迟")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Apple 端侧基础模型（iOS 26 双保护 + 降级占位）

struct SystemModelHealthRow: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "cpu").foregroundStyle(.purple).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text("Apple 端侧基础模型").font(.subheadline)
                #if compiler(>=6.2)
                if #available(iOS 26, *) {
                    let available = SystemLanguageModel.default.isAvailable
                    Text(available ? "可用 · 完全离线" : "当前设备不可用（需 Apple Intelligence）")
                        .font(.caption2)
                        .foregroundStyle(available ? .green : .orange)
                } else {
                    Text("需 iOS 26 或更高版本")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                #else
                Text("需 iOS 26 SDK 编译，当前为降级占位")
                    .font(.caption2).foregroundStyle(.secondary)
                #endif
            }
        }
    }
}

// MARK: - 探测策略设置

struct ProbeSettingsView: View {
    @State var settings: ProbeSettings
    let onSave: (ProbeSettings) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("探针") {
                    Stepper("超时 \(Int(settings.timeout)) 秒",
                            value: $settings.timeout, in: 2...30, step: 1)
                    Stepper("慢延迟阈值 \(settings.slowLatencyMs) ms",
                            value: $settings.slowLatencyMs, in: 200...10_000, step: 200)
                    Stepper("连续失败阈值 \(settings.failureThreshold) 次",
                            value: $settings.failureThreshold, in: 1...10)
                    TextField("探针路径（默认 /models）", text: $settings.probePath)
                        .autocapitalization(.none).disableAutocorrection(true)
                }
                Section {
                    Text("配置只影响探测与建议排序，不修改聊天请求本身。部分自建服务若不支持 /models，请把探针路径改成它支持的轻量 GET 接口（如 /api/tags）。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("探测策略")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { onSave(settings); dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}
