import Foundation
import SwiftUI
import UIKit

// MARK: - 分组容器

/// 带中文标题的分组卡片。
private struct TypeLabSection<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - 主界面

/// 字体排版实验室主界面，可直接无参初始化：TypeLabView()。
struct TypeLabView: View {
    @StateObject private var core = TypeLabCore()
    @State private var showExport = false
    @State private var showExportAlert = false
    @State private var exportMessage = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    previewCard

                    TypeLabSection(title: "预设模板") {
                        presetPicker
                    }
                    TypeLabSection(title: "预览文本") {
                        textEditor
                    }
                    TypeLabSection(title: "字体族") {
                        familySection
                    }
                    TypeLabSection(title: "字号与字重") {
                        sizeAndWeightSection
                    }
                    TypeLabSection(title: "行距与字距") {
                        spacingSection
                    }
                    TypeLabSection(title: "文字与背景配色") {
                        colorSection
                    }
                    TypeLabSection(title: "收藏样式") {
                        favoritesSection
                    }
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("字体排版实验室")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        core.toggleFavorite()
                    } label: {
                        Image(systemName: core.isCurrentFavorited ? "star.fill" : "star")
                    }
                    .help(core.isCurrentFavorited ? "取消收藏" : "收藏当前样式")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showExport = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .help("导出样式配置")
                }
            }
            .sheet(isPresented: $showExport) {
                exportSheet
            }
        }
    }

    // MARK: 实时预览

    /// 按当前样式参数渲染的实时预览卡片。
    private var previewCard: some View {
        let style = core.currentStyle
        let resolvedName = core.resolvedFontName(for: style)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("实时预览", systemImage: "textformat")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(resolvedName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(style.previewText.isEmpty ? "在此输入预览文本" : style.previewText)
                .font(.custom(resolvedName, size: CGFloat(style.fontSize)))
                .lineSpacing(CGFloat(style.lineSpacing))
                .kerning(CGFloat(style.letterSpacing))
                .italic(style.italic)
                .foregroundStyle(core.color(for: style.textHex))
                .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
                .padding(16)
                .background(core.color(for: style.backgroundHex))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(Color(uiColor: .separator), lineWidth: 0.5)
                )
        }
    }

    // MARK: 预设模板

    private var presetPicker: some View {
        Picker("预设模板", selection: Binding(
            get: { () -> TypeLabPreset in core.selectedPreset },
            set: { (value: TypeLabPreset) in core.applyPreset(value) }
        )) {
            ForEach(TypeLabPreset.allCases) { (preset: TypeLabPreset) in
                Text(preset.label).tag(preset)
            }
        }
        .pickerStyle(.segmented)
    }

    // MARK: 文本输入

    private var textEditor: some View {
        TextEditor(text: Binding(
            get: { () -> String in core.currentStyle.previewText },
            set: { (value: String) in
                core.currentStyle.previewText = value
                core.markCustom()
            }
        ))
        .frame(height: 90)
        .scrollContentBackground(.hidden)
        .padding(8)
        .background(Color(uiColor: .tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: 字体族

    private var familySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("当前字体族：\(core.currentStyle.fontFamily)")
                Text("解析字体：\(core.resolvedFontName(for: core.currentStyle))")
                    .lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(core.families.prefix(16)), id: \.self) { (family: String) in
                        Button {
                            core.currentStyle.fontFamily = family
                            core.markCustom()
                        } label: {
                            Text(family).lineLimit(1)
                        }
                        .buttonStyle(.bordered)
                        .tint(family == core.currentStyle.fontFamily ? .blue : .gray)
                    }
                }
            }

            NavigationLink {
                TypeLabFamilyListView(core: core)
            } label: {
                HStack {
                    Image(systemName: "list.bullet")
                    Text("浏览全部 \(core.families.count) 个字体族")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
        }
    }

    // MARK: 字号与字重

    private var sizeAndWeightSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("字号")
                Spacer()
                Text("\(Int(core.currentStyle.fontSize)) pt")
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { () -> Double in core.currentStyle.fontSize },
                set: { (value: Double) in
                    core.currentStyle.fontSize = value
                    core.markCustom()
                }
            ), in: 10...56, step: 1)

            Picker("字重", selection: Binding(
                get: { () -> Int in core.currentStyle.fontWeightIndex },
                set: { (value: Int) in
                    core.currentStyle.fontWeightIndex = value
                    core.markCustom()
                }
            )) {
                ForEach(Array(TypeLabCore.weightOptions.indices), id: \.self) { (index: Int) in
                    Text(TypeLabCore.weightOptions[index].label).tag(index)
                }
            }
            .pickerStyle(.menu)

            Toggle("斜体", isOn: Binding(
                get: { () -> Bool in core.currentStyle.italic },
                set: { (value: Bool) in
                    core.currentStyle.italic = value
                    core.markCustom()
                }
            ))
        }
    }

    // MARK: 行距与字距

    private var spacingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("行距")
                Spacer()
                Text(String(format: "%.1f pt", core.currentStyle.lineSpacing))
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { () -> Double in core.currentStyle.lineSpacing },
                set: { (value: Double) in
                    core.currentStyle.lineSpacing = value
                    core.markCustom()
                }
            ), in: 0...24, step: 0.5)

            HStack {
                Text("字距")
                Spacer()
                Text(String(format: "%.1f pt", core.currentStyle.letterSpacing))
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { () -> Double in core.currentStyle.letterSpacing },
                set: { (value: Double) in
                    core.currentStyle.letterSpacing = value
                    core.markCustom()
                }
            ), in: -3...10, step: 0.1)
        }
    }

    // MARK: 配色

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ColorPicker("文字颜色", selection: Binding(
                get: { () -> Color in core.color(for: core.currentStyle.textHex) },
                set: { (value: Color) in
                    core.currentStyle.textHex = core.hex(for: value)
                    core.markCustom()
                }
            ))
            ColorPicker("背景颜色", selection: Binding(
                get: { () -> Color in core.color(for: core.currentStyle.backgroundHex) },
                set: { (value: Color) in
                    core.currentStyle.backgroundHex = core.hex(for: value)
                    core.markCustom()
                }
            ))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(TypeLabCore.colorPairs) { (pair: TypeLabColorPair) in
                        Button {
                            core.currentStyle.textHex = pair.text
                            core.currentStyle.backgroundHex = pair.background
                            core.markCustom()
                        } label: {
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(core.color(for: pair.background))
                                    .frame(width: 58, height: 34)
                                    .overlay(
                                        Text("Aa")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(core.color(for: pair.text))
                                    )
                                Text(pair.name)
                                    .font(.caption2)
                                    .foregroundStyle(.primary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: 收藏列表

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if core.favorites.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "star")
                    Text("还没有收藏样式，点击右上角星标即可收藏当前排版")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            } else {
                ForEach(core.favorites) { (style: TypeLabStyle) in
                    HStack(spacing: 8) {
                        Button {
                            core.loadFavorite(style)
                        } label: {
                            HStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(core.color(for: style.backgroundHex))
                                    .frame(width: 34, height: 34)
                                    .overlay(
                                        Text("Aa")
                                            .font(.caption)
                                            .foregroundStyle(core.color(for: style.textHex))
                                    )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(style.name)
                                        .font(.subheadline)
                                    Text("\(style.fontFamily) · \(Int(style.fontSize)) pt")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if style.id == core.currentStyle.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.blue)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        Button {
                            core.removeFavorite(style)
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    // MARK: 导出面板

    private var exportSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("以下为当前样式的 JSON 配置，可复制，或保存到 App 文档目录。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(core.exportJSON(for: core.currentStyle))
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color(uiColor: .secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .padding(16)
            }
            .navigationTitle("样式配置 JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { showExport = false }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("复制") {
                        UIPasteboard.general.string = core.exportJSON(for: core.currentStyle)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    let json = core.exportJSON(for: core.currentStyle)
                    if let url = core.saveJSONToFile(json, named: core.currentStyle.name) {
                        exportMessage = "已保存到文档目录：\(url.lastPathComponent)"
                    } else {
                        exportMessage = "保存失败，请稍后重试"
                    }
                    showExportAlert = true
                } label: {
                    Label("保存到文档目录", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .padding(16)
            }
        }
        .alert("导出结果", isPresented: $showExportAlert) {
            Button("好", role: .cancel) { }
        } message: {
            Text(exportMessage)
        }
    }
}

// MARK: - 字体族列表

/// 可搜索的系统字体族列表，选中后直接应用到当前样式。
struct TypeLabFamilyListView: View {
    @ObservedObject var core: TypeLabCore
    @State private var keyword = ""
    @Environment(\.dismiss) private var dismiss

    private var matchedFamilies: [String] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return core.families }
        return core.families.filter { (family: String) in
            family.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        List {
            ForEach(matchedFamilies, id: \.self) { (family: String) in
                Button {
                    core.currentStyle.fontFamily = family
                    core.markCustom()
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(family)
                            Text("\(core.fontNames(for: family).count) 款可用字体")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if family == core.currentStyle.fontFamily {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.blue)
                        }
                    }
                }
            }
        }
        .searchable(text: $keyword, prompt: "搜索字体族")
        .navigationTitle("字体族")
        .navigationBarTitleDisplayMode(.inline)
    }
}
