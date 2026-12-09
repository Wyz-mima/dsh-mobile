import Foundation
import SwiftUI
import UIKit

// MARK: - 颜色工具

/// 自包含的十六进制颜色初始化，避免依赖工程内自定义类型。
extension Color {
    init(hd_hex: String) {
        let cleaned = hd_hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

// MARK: - 小组件

/// 请求方法彩色徽标。
struct HTTPDebuggerMethodBadge: View {
    let method: HTTPDebuggerMethod

    var body: some View {
        Text(method.rawValue)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color(hd_hex: method.colorHex))
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

/// 请求头编辑行。使用回调而非嵌套 Binding，避免对数组元素取绑定的兼容风险。
struct HTTPDebuggerHeaderRow: View {
    let item: HTTPDebuggerHeader
    let onKeyChange: (String) -> Void
    let onValueChange: (String) -> Void
    let onToggle: () -> Void
    let onDelete: () -> Void

    init(item: HTTPDebuggerHeader,
         onKeyChange: @escaping (String) -> Void,
         onValueChange: @escaping (String) -> Void,
         onToggle: @escaping () -> Void,
         onDelete: @escaping () -> Void) {
        self.item = item
        self.onKeyChange = onKeyChange
        self.onValueChange = onValueChange
        self.onToggle = onToggle
        self.onDelete = onDelete
    }

    var body: some View {
        HStack(spacing: 6) {
            Button(action: {
                onToggle()
            }) {
                Image(systemName: item.isEnabled ? "checkmark.square.fill" : "square")
                    .foregroundStyle(item.isEnabled ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)

            TextField("名称", text: Binding(
                get: { return item.key },
                set: { newValue in onKeyChange(newValue) }
            ))
            .textFieldStyle(.roundedBorder)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .frame(maxWidth: .infinity)

            TextField("值", text: Binding(
                get: { return item.value },
                set: { newValue in onValueChange(newValue) }
            ))
            .textFieldStyle(.roundedBorder)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .frame(maxWidth: .infinity)

            Button(role: .destructive, action: {
                onDelete()
            }) {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
        }
        .opacity(item.isEnabled ? 1.0 : 0.5)
    }
}

// MARK: - 主视图

/// HTTP 请求调试台入口，可无参初始化：HTTPDebuggerView()。
/// 三个分页：请求编辑、已保存集合、响应详情。
struct HTTPDebuggerView: View {
    @StateObject private var core = HTTPDebuggerCore()
    @State private var selection: Int = 0
    @State private var showingSaveName = false
    @State private var saveName = ""
    @State private var showPretty = true

    var body: some View {
        NavigationStack {
            TabView(selection: $selection) {
                editorTab
                    .tag(0)
                    .tabItem {
                        Label("请求", systemImage: "square.and.pencil")
                    }
                collectionTab
                    .tag(1)
                    .tabItem {
                        Label("集合", systemImage: "folder")
                    }
                responseTab
                    .tag(2)
                    .tabItem {
                        Label("响应", systemImage: "arrow.left.arrow.right")
                    }
            }
            .navigationTitle("HTTP 请求调试台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    moreMenu
                }
            }
            .alert("请求失败", isPresented: Binding(
                get: { return core.errorMessage != nil },
                set: { if !$0 { core.errorMessage = nil } }
            )) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(core.errorMessage ?? "")
            }
            .alert("保存请求", isPresented: $showingSaveName) {
                TextField("请求名称", text: $saveName)
                Button("取消", role: .cancel) {
                    saveName = ""
                }
                Button("保存") {
                    core.saveCurrentRequest(name: saveName)
                    saveName = ""
                }
            } message: {
                Text("将当前方法、URL、请求头与请求体保存到本地集合。")
            }
        }
    }

    // MARK: 工具栏

    private var moreMenu: some View {
        Menu {
            ForEach(HTTPDebuggerPreset.presets) { preset in
                Button {
                    core.applyPreset(id: preset.id)
                    selection = 0
                } label: {
                    Label(preset.name, systemImage: "bolt.fill")
                }
            }
            Divider()
            Button {
                showingSaveName = true
            } label: {
                Label("保存当前请求", systemImage: "square.and.arrow.down")
            }
            Button {
                core.clearEditor()
                selection = 0
            } label: {
                Label("清空编辑器", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
    }

    // MARK: 请求编辑页

    private var editorTab: some View {
        Form {
            Section("请求行") {
                Picker("方法", selection: $core.method) {
                    ForEach(HTTPDebuggerMethod.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                TextField("https://example.com/path", text: $core.urlString)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .keyboardType(.URL)
            }

            headerSection
            bodySection

            Section {
                sendButton
            } footer: {
                Text("仅支持 http/https，超时 20 秒；明文 http 的 ATS 限制见 README。")
            }
        }
    }

    private var headerSection: some View {
        Section {
            if core.headers.isEmpty {
                Text("暂无请求头，可点击下方添加。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(core.headers.indices), id: \.self) { index in
                    let headerID = core.headers[index].id
                    HTTPDebuggerHeaderRow(
                        item: core.headers[index],
                        onKeyChange: { newValue in
                            core.headers[index].key = newValue
                        },
                        onValueChange: { newValue in
                            core.headers[index].value = newValue
                        },
                        onToggle: {
                            core.headers[index].isEnabled.toggle()
                        },
                        onDelete: {
                            core.removeHeader(id: headerID)
                        }
                    )
                }
            }

            Button {
                core.addHeader()
            } label: {
                Label("添加请求头", systemImage: "plus")
            }
        } header: {
            HStack {
                Text("请求头")
                Spacer()
                Text("\(core.headers.filter { $0.isEnabled && !$0.key.isEmpty }.count) 项启用")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var bodySection: some View {
        Section {
            TextEditor(text: $core.body)
                .font(Font.system(size: 13, design: .monospaced))
                .frame(height: 130)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                )
            if !core.method.allowsBody {
                Text("GET 请求不会发送请求体；切换为 POST/PUT/DELETE 后生效。")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("请求体")
        }
    }

    private var sendButton: some View {
        Button {
            Task {
                await core.send()
                if core.lastResponse != nil {
                    selection = 2
                }
            }
        } label: {
            HStack {
                Image(systemName: "paperplane.fill")
                Text(core.isSending ? "发送中…" : "发送请求")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(core.isSending)
    }

    // MARK: 集合页

    private var collectionTab: some View {
        List {
            if core.savedRequests.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "folder")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("还没有保存的请求")
                        .font(.headline)
                    Text("在“请求”页右上角菜单选择“保存当前请求”。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else {
                ForEach(core.savedRequests) { item in
                    Button {
                        core.applySavedRequest(id: item.id)
                        selection = 0
                    } label: {
                        HStack(spacing: 8) {
                            HTTPDebuggerMethodBadge(method: item.method)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(item.urlString)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            core.deleteSavedRequest(id: item.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    // MARK: 响应页

    private var responseTab: some View {
        Group {
            if let response = core.lastResponse {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        statusCard(response)
                        headerCard(response)
                        bodyCard(response)
                    }
                    .padding()
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.left.arrow.right.circle")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("尚无响应")
                        .font(.headline)
                    Text("在“请求”页填写信息并发送后，结果会显示在这里。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            }
        }
    }

    private func statusCard(_ response: HTTPDebuggerResponse) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                HTTPDebuggerMethodBadge(method: response.method)
                Text(response.statusDescription)
                    .font(.headline)
                    .foregroundStyle(response.isSuccess ? Color.green : Color.red)
                Spacer(minLength: 0)
                if response.isSuccess {
                    Label("成功", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                } else {
                    Label("非 2xx", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            HStack(spacing: 16) {
                Label(response.durationText, systemImage: "clock")
                Label(response.sizeText, systemImage: "arrow.down.circle")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Text(response.urlString)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(uiColor: .secondarySystemBackground)))
    }

    private func headerCard(_ response: HTTPDebuggerResponse) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("响应头摘要", systemImage: "list.bullet.rectangle")
                .font(.subheadline.weight(.semibold))
            Text(response.headerSummary)
                .font(Font.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(uiColor: .secondarySystemBackground)))
    }

    private func bodyCard(_ response: HTTPDebuggerResponse) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("响应体", systemImage: "doc.text")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                if response.isJSON {
                    Picker("显示", selection: $showPretty) {
                        Text("美化").tag(true)
                        Text("原始").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                }
            }
            Text(response.isJSON && showPretty ? response.bodyPretty : response.bodyRaw)
                .font(Font.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(uiColor: .tertiarySystemBackground)))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(uiColor: .secondarySystemBackground)))
    }
}
