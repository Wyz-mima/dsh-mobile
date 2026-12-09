import Foundation
import SwiftUI
import UIKit

// MARK: - 添加订阅源表单

/// 新增 ics 订阅源的弹窗表单：只收集名称与 URL 字符串。
struct CalendarSubscriberAddSourceView: View {
    let core: CalendarSubscriberCore

    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""
    @State private var urlString: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("订阅源信息") {
                    TextField("名称，例如：团队日程", text: $name)
                    TextField("ics 地址（仅本地模拟）", text: $urlString)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                }
                Section("说明") {
                    Text("此处只保存名称与 URL 字符串用于离线演示，不会发起任何网络请求；添加后可在订阅源列表中启用或停用。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("添加订阅源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if core.addSource(name: name, urlString: urlString) {
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 主视图

/// 日历订阅管理入口，可无参初始化：CalendarSubscriberView()。
struct CalendarSubscriberView: View {
    @StateObject private var core = CalendarSubscriberCore()
    @State private var page: Int = 0
    @State private var showingAddSource = false
    @State private var showingClearConfirm = false
    @State private var inputText: String = ""
    @State private var outputText: String = ""

    init() {}

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                pagePicker
                if !core.statusMessage.isEmpty {
                    Text(core.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                content
            }
            .navigationTitle("日历订阅管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingAddSource = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAddSource) {
                CalendarSubscriberAddSourceView(core: core)
            }
            .alert("清空事件", isPresented: $showingClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    core.clearEvents()
                    outputText = ""
                }
            } message: {
                Text("将删除全部已解析的事件，此操作不可撤销。")
            }
        }
    }

    // MARK: 分页

    private var pagePicker: some View {
        Picker("分页", selection: $page) {
            Text("订阅源").tag(0)
            Text("事件").tag(1)
            Text("导入导出").tag(2)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
    }

    @ViewBuilder
    private var content: some View {
        if page == 0 {
            sourcesPane
        } else if page == 1 {
            eventsPane
        } else {
            ioPane
        }
    }

    // MARK: 订阅源分页

    private var sourcesPane: some View {
        ZStack {
            List {
                Section("导入目标") {
                    Picker("关联订阅源", selection: Binding(
                        get: { return core.selectedSourceID },
                        set: { core.selectedSourceID = $0 }
                    )) {
                        Text("本地导入").tag(Optional<UUID>.none)
                        ForEach(core.sources) { source in
                            Text(source.displayName).tag(Optional(source.id))
                        }
                    }
                }
                Section {
                    ForEach(core.sources) { source in
                        sourceRow(source)
                    }
                    .onDelete { indexSet in
                        let ids = indexSet.compactMap { index -> UUID? in
                            guard core.sources.indices.contains(index) else { return nil }
                            return core.sources[index].id
                        }
                        ids.forEach { core.deleteSource(id: $0) }
                    }
                } header: {
                    Text("订阅源列表 · \(core.sources.count)")
                }
                Section {
                    Button("模拟刷新（离线）") {
                        core.simulateRefresh()
                    }
                    Text("订阅源只保存名称与 URL 字符串，不会真实联网；停用的订阅源其事件不会显示。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if core.sources.isEmpty {
                emptySources
            }
        }
    }

    /// 单个订阅源行：显示名称、URL，并提供启用开关与删除菜单。
    private func sourceRow(_ source: CalendarSubscriptionSource) -> some View {
        let toggleBinding = Binding(
            get: { return source.isEnabled },
            set: { _ in core.toggleSource(id: source.id) }
        )
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(source.displayName)
                    .font(.subheadline.weight(.semibold))
                Text(source.urlString)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Toggle("", isOn: toggleBinding)
                .labelsHidden()
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .contextMenu {
            Button(role: .destructive) {
                core.deleteSource(id: source.id)
            } label: {
                Label("删除订阅源", systemImage: "trash")
            }
        }
    }

    private var emptySources: some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("还没有订阅源")
                .font(.headline)
            Text("点击右上角 + 添加，URL 仅作离线演示。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }

    // MARK: 事件分页

    private var eventsPane: some View {
        let events = core.visibleEvents
        let conflicts = core.conflictingEventIDs()
        return ZStack {
            List {
                Section {
                    ForEach(events) { event in
                        eventRow(event, hasConflict: conflicts.contains(event.id))
                    }
                } header: {
                    HStack {
                        Text("解析事件 · \(events.count)")
                        Spacer(minLength: 0)
                        if conflicts.isEmpty {
                            Label("无冲突", systemImage: "checkmark.circle")
                                .foregroundStyle(.secondary)
                        } else {
                            Label("\(conflicts.count) 个冲突", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                    .font(.caption)
                }
            }
            if events.isEmpty {
                emptyEvents
            }
        }
    }

    /// 单个解析事件行，冲突事件以橙色描边标记。
    private func eventRow(_ event: CalendarParsedEvent, hasConflict: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(event.summary)
                    .font(.subheadline.weight(.semibold))
                if hasConflict {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Spacer(minLength: 0)
                Text(event.sourceName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(event.timeRangeText)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if !event.eventDescription.isEmpty {
                Text(event.eventDescription)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 3)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(hasConflict ? Color.orange.opacity(0.7) : Color.clear, lineWidth: 1)
        )
    }

    private var emptyEvents: some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("还没有解析事件")
                .font(.headline)
            Text("前往「导入导出」粘贴 ics 文本，或载入示例。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }

    // MARK: 导入导出分页

    private var ioPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                icsInputSection
                Divider()
                icsOutputSection
                Divider()
                clearEventsSection
            }
            .padding()
        }
    }

    /// ics 文本输入与导入。
    private var icsInputSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("1. 粘贴或输入 ics 文本")
                .font(.headline)
            TextEditor(text: $inputText)
                .font(.caption)
                .frame(height: 160)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                )
            HStack(spacing: 10) {
                Button("载入示例") {
                    inputText = core.sampleICS()
                }
                .buttonStyle(.bordered)
                Button("解析并导入") {
                    let added = core.importICS(inputText)
                    if added > 0 {
                        page = 1
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    /// ics 文本导出与复制。
    private var icsOutputSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("2. 导出当前事件")
                .font(.headline)
            Text("将可见事件序列化为标准 .ics 文本，日期为 UTC。")
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView {
                Text(outputText.isEmpty ? "点击下方按钮生成导出文本。" : outputText)
                    .font(.caption2)
                    .monospaced()
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 170)
            .padding(8)
            .background(Color.gray.opacity(0.08))
            .cornerRadius(8)
            HStack(spacing: 10) {
                Button("生成导出文本") {
                    outputText = core.exportedText()
                    core.statusMessage = "已生成包含 \(core.visibleEvents.count) 个事件的 ics 文本。"
                }
                .buttonStyle(.bordered)
                Button("复制") {
                    UIPasteboard.general.string = outputText
                    core.statusMessage = "已复制到剪贴板。"
                }
                .buttonStyle(.bordered)
                .disabled(outputText.isEmpty)
            }
        }
    }

    private var clearEventsSection: some View {
        Button(role: .destructive) {
            showingClearConfirm = true
        } label: {
            Label("清空全部事件", systemImage: "trash")
        }
        .buttonStyle(.bordered)
    }
}
