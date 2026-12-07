//
//  NativeToolsView.swift
//  DSHMobile —— 原生工具箱：授权管理 / 权限引导 / 试运行
//
//  自包含 SwiftUI 视图，依赖同目录 NativeToolsService.swift。
//  拆成多个小 View，避免复杂 ViewBuilder 导致类型检查超时。
//  iOS 17+，Swift 5.9，无第三方依赖。
//

import SwiftUI
import UIKit

struct NativeToolsView: View {
    @ObservedObject private var service = NativeToolsService.shared
    @State private var showSchema = false
    @State private var testTool = NativeToolName.deviceInfo
    @State private var testArgs = "{}"
    @State private var testOutput = "尚未运行"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("下列能力可被 AI 通过工具调用触发。开关决定哪些工具对 AI 可见；系统权限未授予时，调用会返回引导信息。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("工具与授权") {
                    ForEach(service.tools) { tool in
                        NativeToolRow(tool: tool, service: service)
                    }
                }

                Section("系统权限") {
                    ForEach(NativeToolPermission.allCases, id: \.rawValue) { kind in
                        if kind != .none {
                            NativePermissionRow(kind: kind, service: service)
                        }
                    }
                }

                Section("工具定义") {
                    Button {
                        showSchema = true
                    } label: {
                        HStack {
                            Image(systemName: "doc.text.magnifyingglass")
                            Text("查看传给 AI 的 tools JSON（\(service.toolDefinitions().count) 个）")
                        }
                    }
                }

                Section("最近调用") {
                    if service.recentCalls.isEmpty {
                        Text("暂无调用记录").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(service.recentCalls) { record in
                            NativeCallRow(record: record)
                        }
                    }
                }

                Section("试运行") {
                    NativeToolTester(
                        service: service,
                        tool: $testTool,
                        args: $testArgs,
                        output: $testOutput
                    )
                }
            }
            .navigationTitle("原生工具箱")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await service.refreshPermissionStates() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .sheet(isPresented: $showSchema) {
                NativeSchemaView(text: service.toolsJSON())
            }
        }
        .task {
            await service.refreshPermissionStates()
        }
    }

    /// 从任意视图跳到本 App 的系统设置页。
    static func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}

// MARK: - 单个工具行（开关 + 权限状态）

private struct NativeToolRow: View {
    let tool: NativeTool
    @ObservedObject var service: NativeToolsService

    private var state: NativeToolPermissionState {
        service.permissionState(for: tool.permission)
    }

    private var toggle: Binding<Bool> {
        Binding(
            get: { service.isEnabled(tool.name) },
            set: { service.setEnabled($0, for: tool.name) }
        )
    }

    private var symbolName: String {
        switch tool.name {
        case NativeToolName.calendar:   return "calendar.badge.plus"
        case NativeToolName.reminder:   return "bell.badge"
        case NativeToolName.clipboard:  return "doc.on.clipboard"
        case NativeToolName.notification: return "bell"
        case NativeToolName.contacts:   return "person.crop.circle"
        case NativeToolName.openLink:   return "safari"
        case NativeToolName.deviceInfo: return "iphone"
        case NativeToolName.speak:      return "speaker.wave.2"
        default:                        return "wrench"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbolName)
                .foregroundStyle(.blue)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(tool.name)
                        .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                    Spacer()
                    Toggle("", isOn: toggle).labelsHidden()
                }
                Text(tool.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    Image(systemName: state.needsGuidance ? "exclamationmark.triangle" : "checkmark.circle")
                    Text("\(tool.permission.displayName) · \(state.label)")
                }
                .font(.caption2)
                .foregroundStyle(state.needsGuidance ? .orange : .green)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 权限行（请求授权 / 去设置）

private struct NativePermissionRow: View {
    let kind: NativeToolPermission
    @ObservedObject var service: NativeToolsService

    private var state: NativeToolPermissionState {
        service.permissionState(for: kind)
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.displayName).font(.subheadline)
                Text(state.guidance)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            permissionAction
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var permissionAction: some View {
        if state == .notDetermined {
            Button("请求") {
                Task { await service.requestPermission(kind) }
            }
            .buttonStyle(.borderless)
        } else if state.needsGuidance {
            Button("去设置") {
                NativeToolsView.openAppSettings()
            }
            .buttonStyle(.borderless)
        } else {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        }
    }
}

// MARK: - 调用记录行

private struct NativeCallRow: View {
    let record: NativeToolCallRecord

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: record.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(record.ok ? .green : .red)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.name)
                    .font(.system(.caption, design: .monospaced))
                Text(record.message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }
}

// MARK: - 试运行面板

private struct NativeToolTester: View {
    @ObservedObject var service: NativeToolsService
    @Binding var tool: String
    @Binding var args: String
    @Binding var output: String

    var body: some View {
        Picker("工具", selection: $tool) {
            ForEach(service.tools) { item in
                Text(item.name).tag(item.name)
            }
        }
        TextEditor(text: $args)
            .frame(minHeight: 70)
            .font(.system(.caption, design: .monospaced))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.secondary.opacity(0.3), lineWidth: 0.5)
            )
        Button("试运行") { run() }
        Text(output)
            .font(.system(.caption2, design: .monospaced))
            .textSelection(.enabled)
    }

    private func run() {
        let parsed = (try? JSONSerialization.jsonObject(
            with: Data(args.utf8)) as? [String: Any]) ?? [:]
        let name = tool
        Task {
            let payload = await service.execute(name: name, args: parsed)
            let text = render(payload)
            // 结果回写 @State 明确切回主线程。
            await MainActor.run { output = text }
        }
    }

    private func render(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(
            withJSONObject: payload, options: [.prettyPrinted]
        ) else { return "\(payload)" }
        return String(data: data, encoding: .utf8) ?? "\(payload)"
    }
}

// MARK: - tools JSON 预览

private struct NativeSchemaView: View {
    let text: String

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.system(.caption2, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("Tools JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("复制") { UIPasteboard.general.string = text }
                }
            }
        }
    }
}
