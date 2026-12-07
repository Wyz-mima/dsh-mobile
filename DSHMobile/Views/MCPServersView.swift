import SwiftUI

// ============================================================================
// MCP 服务器管理界面
// 从「新功能」聚合中心 present 即可，无需 environmentObject。
// Body 拆成多个小计算属性/函数，避免 SwiftUI 类型检查超时。
// ============================================================================

struct MCPServersView: View {
    @ObservedObject private var store = MCPServerStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var editing: MCPServerConfig?
    @State private var showEditor = false
    @State private var testingID: UUID?
    @State private var testText = ""

    var body: some View {
        NavigationStack {
            List {
                serverSection
                toolsSection
                footSection
            }
            .navigationTitle("MCP 服务器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showEditor) { editorSheet }
        }
    }

    // MARK: 分区

    private var serverSection: some View {
        Section("MCP 服务器") {
            if store.servers.isEmpty {
                Text("还没有 MCP server。点右上角 + 添加一个 Streamable HTTP 地址。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(store.servers) { server in
                serverRow(server)
            }
        }
    }

    private var toolsSection: some View {
        Section("工具缓存（\(store.tools.count)）") {
            if store.tools.isEmpty {
                Text("点下方「刷新工具」从已启用的 server 拉取 tools/list。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(store.tools) { item in
                toolRow(item)
            }
            Button {
                Task { @MainActor in await store.refreshTools() }
            } label: {
                Label("刷新工具", systemImage: "arrow.triangle.2.circlepath")
            }
        }
    }

    private var footSection: some View {
        Section {
            if !store.lastMessage.isEmpty {
                Text(store.lastMessage).font(.caption).foregroundStyle(.secondary)
            }
            Text("MCP 工具会以 mcp__服务器__工具名 加入 function calling。连本地/局域网 HTTP 服务需在 Info.plist 开启 NSAllowsLocalNetworking。")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                editing = MCPServerConfig()
                showEditor = true
            } label: { Image(systemName: "plus") }
            Button("完成") { store.save(); dismiss() }
        }
    }

    @ViewBuilder
    private var editorSheet: some View {
        if let server = editing {
            MCPServerEditor(server: server) { saved in
                if store.servers.contains(where: { $0.id == saved.id }) {
                    store.update(saved)
                } else {
                    store.add(saved)
                }
            }
        }
    }

    // MARK: 行

    private func toolRow(_ item: MCPDiscoveredTool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.tool.name).font(.subheadline).fontWeight(.medium)
            Text(item.tool.desc.isEmpty ? "无描述" : item.tool.desc)
                .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        }
    }

    private func serverRow(_ server: MCPServerConfig) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            serverRowHeader(server)
            serverRowActions(server)
            if testingID == server.id, !testText.isEmpty {
                Text(testText).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { store.remove(server) } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func serverRowHeader(_ server: MCPServerConfig) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "plug").foregroundStyle(.blue).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(server.displayName).font(.subheadline).fontWeight(.medium)
                Text(server.baseURL.isEmpty ? "未填地址" : server.baseURL)
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                if server.useSSE {
                    Text("SSE 流式").font(.caption2).foregroundStyle(.purple)
                }
            }
            Spacer()
            Toggle("", isOn: binding(for: server.id))
                .labelsHidden().frame(width: 46)
        }
    }

    private func serverRowActions(_ server: MCPServerConfig) -> some View {
        HStack(spacing: 10) {
            Button {
                test(server)
            } label: {
                Label(testingID == server.id ? "测试中" : "测试连接",
                      systemImage: "waveform.path.ecg").font(.caption)
            }
            .buttonStyle(.bordered)
            .disabled(testingID != nil)

            Button {
                editing = server
                showEditor = true
            } label: {
                Label("编辑", systemImage: "pencil").font(.caption)
            }
            .buttonStyle(.bordered)

            Text("\(store.tools.filter { $0.serverID == server.id }.count) 个工具")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func binding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { store.servers.first(where: { $0.id == id })?.enabled ?? false },
            set: { value in
                if let i = store.servers.firstIndex(where: { $0.id == id }) {
                    store.servers[i].enabled = value
                    store.save()
                }
            }
        )
    }

    private func test(_ server: MCPServerConfig) {
        Task { @MainActor in
            testingID = server.id
            testText = "测试中…"
            let result = await store.test(server)
            testText = "\(result.ok ? "✓" : "✗") \(result.message) · \(result.latencyMS) ms"
            testingID = nil
        }
    }
}

// MARK: - 添加 / 编辑

struct MCPServerEditor: View {
    @State var server: MCPServerConfig
    let onSave: (MCPServerConfig) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var testText = ""

    var body: some View {
        NavigationStack {
            Form {
                basicSection
                advancedSection
                testSection
                hintSection
            }
            .navigationTitle("编辑 MCP 服务器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { onSave(server); dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
            }
        }
    }

    private var basicSection: some View {
        Section("基本信息") {
            TextField("名称（如：文件系统）", text: $server.name)
            TextField("MCP Base URL（如 http://127.0.0.1:3000/mcp）", text: $server.baseURL)
                .autocapitalization(.none).disableAutocorrection(true)
            Toggle("启用", isOn: $server.enabled)
        }
    }

    private var advancedSection: some View {
        Section("认证与高级") {
            SecureField("Bearer Token（可选）", text: $server.bearerToken)
                .autocapitalization(.none).disableAutocorrection(true)
            Toggle("SSE 流式响应（可选）", isOn: $server.useSSE)
            Text("默认用请求-响应，兼容性最好；只有服务端强制推 event-stream 时才打开 SSE。")
                .font(.caption2).foregroundStyle(.secondary)
            Stepper("超时：\(Int(server.timeout)) 秒", value: $server.timeout, in: 5...120, step: 5)
        }
    }

    private var testSection: some View {
        Section {
            Button {
                Task { @MainActor in
                    testText = "测试中…"
                    let result = await MCPServerStore.shared.test(server)
                    testText = "\(result.ok ? "✓" : "✗") \(result.message) · \(result.latencyMS) ms"
                }
            } label: {
                Label("测试连接", systemImage: "waveform.path.ecg")
            }
            if !testText.isEmpty {
                Text(testText).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var hintSection: some View {
        Section {
            Text("连接成功后回到列表点「刷新工具」。MCP 工具以 mcp__服务器__工具名 加入对话工具集，由 AI 自动调用。")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}
