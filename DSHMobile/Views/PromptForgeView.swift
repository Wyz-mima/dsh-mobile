import Foundation
import SwiftUI
import UIKit

// MARK: - AI 生图提示词工坊主界面（可无参初始化：PromptForgeView()）
struct PromptForgeView: View {
    @StateObject private var core = PromptForgeCore()

    @State private var selectedCategory: PFCategory = .subject
    @State private var searchText = ""
    @State private var showTemplateSheet = false
    @State private var showHistorySheet = false
    @State private var showAddTermSheet = false
    @State private var polishResult: PFPolishResult?
    @State private var toast: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    previewCard
                    categoryBar
                    weightHintCard
                    termsSection
                }
                .padding()
            }
            .navigationTitle("AI 生图提示词工坊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showHistorySheet = true
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showTemplateSheet = true
                    } label: {
                        Image(systemName: "folder")
                    }
                }
            }
            .sheet(isPresented: $showTemplateSheet) {
                PFTemplateManagerView(core: core)
            }
            .sheet(isPresented: $showHistorySheet) {
                PFHistoryListView(core: core)
            }
            .sheet(isPresented: $showAddTermSheet) {
                PFAddTermView(core: core, category: selectedCategory)
            }
            .sheet(item: $polishResult) { (result: PFPolishResult) in
                PFPolishResultView(result: result, core: core)
            }
            .overlay(alignment: .bottom) {
                toastView
            }
        }
    }

    // MARK: 实时提示词预览卡片
    private var previewCard: some View {
        let prompt = core.buildPrompt()
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("实时预览", systemImage: "eye")
                    .font(.headline)
                Spacer()
                Text("已选 \(core.selectedKeys.count) 项")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.gray.opacity(0.10))
                if prompt.isEmpty {
                    Text("勾选下方词条后，完整提示词会实时显示在这里")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(12)
                } else {
                    Text(prompt)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
            }
            .frame(minHeight: 96, alignment: .topLeading)

            HStack(spacing: 10) {
                Button {
                    copyPrompt(prompt)
                } label: {
                    Label("复制提示词", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(prompt.isEmpty)

                Button {
                    runPolish()
                } label: {
                    if core.isPolishing {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Label("AI 润色", systemImage: "wand.and.stars")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.bordered)
                .disabled(prompt.isEmpty || core.isPolishing)
            }

            if core.usedFallback {
                Text("上次润色使用了本地模板扩写（网络不可用，已自动降级）")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.blue.opacity(0.08)))
    }

    // MARK: 分类切换栏
    private var categoryBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("选择分类").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PFCategory.allCases) { (category: PFCategory) in
                        Button {
                            selectedCategory = category
                            searchText = ""
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: category.symbol)
                                Text(category.rawValue)
                                    .font(.caption)
                            }
                            .frame(minWidth: 64)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(category == selectedCategory
                                          ? Color.blue.opacity(0.20)
                                          : Color.gray.opacity(0.10))
                            )
                            .foregroundStyle(category == selectedCategory ? Color.blue : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Text(selectedCategory.hint)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 权重语法提示
    private var weightHintCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("权重语法", systemImage: "info.circle")
                .font(.subheadline)
                .bold()
            Text(core.weightHint())
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.08)))
    }

    // MARK: 词条列表
    private var termsSection: some View {
        let items = core.terms(for: selectedCategory, matching: searchText)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(selectedCategory.rawValue)词条")
                    .font(.headline)
                Spacer()
                Button("添加自定义") {
                    showAddTermSheet = true
                }
                .font(.caption)
            }

            TextField("搜索中文或英文词条", text: $searchText)
                .textFieldStyle(.roundedBorder)

            if items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("没有匹配的词条")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding()
            } else {
                ForEach(items) { (term: PFTerm) in
                    termRow(term)
                }
            }

            if !core.selectedKeys.isEmpty {
                HStack {
                    Spacer()
                    Button("清空全部勾选") {
                        core.clearSelection()
                    }
                    .font(.caption)
                    .foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: 单条词条
    private func termRow(_ term: PFTerm) -> some View {
        let selected = core.isSelected(term.key)
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                core.toggle(key: term.key)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.blue : Color.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(term.label)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Text(term.token)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if term.isCustom {
                HStack {
                    Spacer()
                    Button("删除此自定义词条") {
                        core.deleteCustomTerm(key: term.key)
                    }
                    .font(.caption)
                    .foregroundStyle(.red)
                }
            }

            if selected {
                HStack(spacing: 8) {
                    Text("权重")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: weightBinding(for: term), in: 0.5...2.0, step: 0.05)
                    Text(String(format: "%.2f", core.weight(for: term)))
                        .font(.caption.monospacedDigit())
                        .frame(width: 42, alignment: .trailing)
                    Button("重置") {
                        core.resetWeight(key: term.key)
                    }
                    .font(.caption)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(selected ? Color.blue.opacity(0.10) : Color.gray.opacity(0.06))
        )
    }

    // MARK: 权重绑定
    private func weightBinding(for term: PFTerm) -> Binding<Double> {
        return Binding<Double>(
            get: { () -> Double in
                return core.weight(for: term)
            },
            set: { (value: Double) in
                core.setWeight(key: term.key, value: value)
            }
        )
    }

    // MARK: 复制提示词
    private func copyPrompt(_ text: String) {
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        core.recordHistory(text)
        showToast("已复制到剪贴板")
    }

    // MARK: 执行 AI 润色
    private func runPolish() {
        Task { @MainActor in
            let result = await core.polishPrompt()
            polishResult = result
        }
    }

    // MARK: 轻提示
    private func showToast(_ message: String) {
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toast == message {
                toast = nil
            }
        }
    }

    private var toastView: some View {
        Group {
            if let message = toast {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.black.opacity(0.75)))
                    .padding(.bottom, 20)
            }
        }
        .animation(.easeInOut, value: toast)
    }
}

// MARK: - 模板管理
struct PFTemplateManagerView: View {
    @ObservedObject var core: PromptForgeCore
    @Environment(\.dismiss) private var dismiss

    @State private var newName = ""
    @State private var renameTarget: PFTemplate?

    var body: some View {
        NavigationStack {
            List {
                Section(header: Text("保存当前配置"), footer: Text("保存后可在任意时间一键恢复勾选词条")) {
                    HStack {
                        TextField("输入模板名称", text: $newName)
                        Button("保存") {
                            if core.saveTemplate(name: newName) {
                                newName = ""
                            }
                        }
                    }
                }

                Section(header: Text("已保存模板")) {
                    if core.templates.isEmpty {
                        Text("暂无模板，勾选词条后保存即可复用")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(core.templates) { (template: PFTemplate) in
                            templateRow(template)
                        }
                    }
                }
            }
            .navigationTitle("模板管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $renameTarget) { (template: PFTemplate) in
                PFRenameTemplateView(core: core, template: template)
            }
        }
    }

    private func templateRow(_ template: PFTemplate) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(template.name)
                    .font(.headline)
                Spacer()
                Text(core.formattedDate(template.createdAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(template.promptText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            HStack(spacing: 14) {
                Button("应用") {
                    core.applyTemplate(template)
                    dismiss()
                }
                Button("重命名") {
                    renameTarget = template
                }
                Button("删除", role: .destructive) {
                    core.deleteTemplate(id: template.id)
                }
            }
            .font(.caption)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 重命名模板
struct PFRenameTemplateView: View {
    @ObservedObject var core: PromptForgeCore
    let template: PFTemplate

    @State private var name: String
    @Environment(\.dismiss) private var dismiss

    init(core: PromptForgeCore, template: PFTemplate) {
        self.core = core
        self.template = template
        _name = State(initialValue: template.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("模板名称")) {
                    TextField("输入新名称", text: $name)
                }
            }
            .navigationTitle("重命名模板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        core.renameTemplate(id: template.id, name: name)
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - 提示词历史
struct PFHistoryListView: View {
    @ObservedObject var core: PromptForgeCore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if core.history.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "clock")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("还没有历史记录，复制或润色提示词后会自动记录")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                } else {
                    ForEach(core.history) { (item: PFHistoryItem) in
                        historyRow(item)
                    }
                }
            }
            .navigationTitle("提示词历史")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("清空", role: .destructive) {
                        core.clearHistory()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func historyRow(_ item: PFHistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(core.formattedDate(item.createdAt))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(item.promptText)
                .font(.caption)
                .textSelection(.enabled)
            HStack(spacing: 14) {
                Button("复制") {
                    UIPasteboard.general.string = item.promptText
                }
                Button("删除", role: .destructive) {
                    core.deleteHistory(id: item.id)
                }
            }
            .font(.caption)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - AI 润色结果
struct PFPolishResultView: View {
    let result: PFPolishResult
    @ObservedObject var core: PromptForgeCore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Label(result.notice, systemImage: result.usedFallback ? "exclamationmark.triangle" : "checkmark.seal")
                        .font(.subheadline)
                        .foregroundStyle(result.usedFallback ? Color.orange : Color.green)

                    Text(result.text)
                        .font(.footnote)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.08)))

                    Text("结果已自动保存到提示词历史，可复制后粘贴到任意生图工具使用。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("润色结果")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("复制") {
                        UIPasteboard.general.string = result.text
                    }
                }
            }
        }
    }
}

// MARK: - 添加自定义词条
struct PFAddTermView: View {
    @ObservedObject var core: PromptForgeCore
    let category: PFCategory

    @State private var label = ""
    @State private var token = ""
    @State private var weight: Double = 1.0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("词条信息")) {
                    TextField("中文名称", text: $label)
                    TextField("英文提示词", text: $token)
                }
                Section(header: Text("权重"), footer: Text("1.00 表示不加权重语法，可拖动调整")) {
                    Slider(value: $weight, in: 0.5...2.0, step: 0.05)
                    Text(String(format: "%.2f", weight))
                        .font(.caption.monospacedDigit())
                }
            }
            .navigationTitle("添加\(category.rawValue)词条")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("添加") {
                        if core.addCustomTerm(category: category, label: label, token: token, weight: weight) {
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}
