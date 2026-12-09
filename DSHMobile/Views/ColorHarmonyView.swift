import Foundation
import SwiftUI
import UIKit

// MARK: - 色卡

/// 单个色卡：大色块 + 叠加其上的色值文字。
/// 文字全部使用 Text 叠加实现，不在 Canvas 内绘制文字。
struct ColorHarmonySwatch: View {
    let color: ColorHarmonyColor
    let caption: String

    /// 按背景亮度选择黑字或白字，保证色值文字可读。
    private var textColor: Color {
        return ColorHarmonyMath.relativeLuminance(color) > 0.45 ? Color.black : Color.white
    }

    var body: some View {
        VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 12)
                .fill(color.swiftUIColor)
                .frame(height: 88)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(caption)
                            .font(.caption2.weight(.semibold))
                        Text(ColorHarmonyMath.hex(color))
                            .font(.caption2)
                            .monospacedDigit()
                    }
                    .foregroundStyle(textColor)
                    .padding(8)
                }

            Text(ColorHarmonyMath.rgbString(color))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

// MARK: - 主视图

/// 色彩搭配工坊入口，支持无参初始化：ColorHarmonyView()。
struct ColorHarmonyView: View {
    @StateObject private var core = ColorHarmonyCore()

    @State private var tabIndex: Int = 0
    @State private var favoriteName: String = ""
    @State private var showSaveAlert: Bool = false

    @State private var converterInput: String = "#4A7CFF"
    @State private var converterFormat: Int = 0

    @State private var foregroundColor: ColorHarmonyColor = ColorHarmonyColor(r: 255, g: 255, b: 255)
    @State private var backgroundColor: ColorHarmonyColor = ColorHarmonyColor(r: 30, g: 40, b: 60)

    @State private var exportTitle: String = ""
    @State private var exportText: String = ""
    @State private var showExportSheet: Bool = false
    @State private var showClearConfirm: Bool = false

    private let gridColumns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    /// 导出类型。
    private enum ExportKind {
        case json
        case css
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("功能", selection: $tabIndex) {
                    Text("配色").tag(0)
                    Text("转换").tag(1)
                    Text("对比").tag(2)
                    Text("收藏").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)

                if tabIndex == 0 {
                    harmonyPanel
                } else if tabIndex == 1 {
                    converterPanel
                } else if tabIndex == 2 {
                    contrastPanel
                } else {
                    favoritesPanel
                }
            }
            .navigationTitle("色彩搭配工坊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            prepareExport(kind: .json)
                        } label: {
                            Label("导出 JSON", systemImage: "curlybraces")
                        }
                        Button {
                            prepareExport(kind: .css)
                        } label: {
                            Label("导出 CSS 变量", systemImage: "number")
                        }
                        Divider()
                        Button(role: .destructive) {
                            showClearConfirm = true
                        } label: {
                            Label("清空收藏", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showExportSheet) {
                exportSheet
            }
            .alert("收藏当前方案", isPresented: $showSaveAlert) {
                TextField("方案名称", text: $favoriteName)
                Button("取消", role: .cancel) {
                    favoriteName = ""
                }
                Button("保存") {
                    if core.addFavorite(name: favoriteName) {
                        favoriteName = ""
                    }
                }
            } message: {
                Text("将当前基色与生成的 5 个色值保存到本地收藏。")
            }
            .alert("清空收藏", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    core.clearFavorites()
                }
            } message: {
                Text("确定删除全部已收藏的配色方案吗？此操作不可撤销。")
            }
        }
    }

    // MARK: - 通用绑定

    /// 把 ColorHarmonyColor 的 Binding 桥接为 ColorPicker 需要的 Binding<Color>。
    /// UIColor 取分量失败时保留原值，避免解包崩溃。
    private func colorBinding(for binding: Binding<ColorHarmonyColor>) -> Binding<Color> {
        return Binding(
            get: {
                return binding.wrappedValue.swiftUIColor
            },
            set: { newColor in
                let uiColor = UIColor(newColor)
                var red: CGFloat = 0
                var green: CGFloat = 0
                var blue: CGFloat = 0
                var alpha: CGFloat = 0
                if uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
                    let converted = ColorHarmonyColor(r: Int((red * 255.0).rounded()),
                                                      g: Int((green * 255.0).rounded()),
                                                      b: Int((blue * 255.0).rounded()))
                    binding.wrappedValue = converted
                }
            }
        )
    }

    /// 规则 Picker 的绑定，切换时同步写入 UserDefaults。
    private var ruleBinding: Binding<ColorHarmonyRule> {
        return Binding(
            get: {
                return core.selectedRule
            },
            set: { newRule in
                core.selectRule(newRule)
            }
        )
    }

    // MARK: - 配色方案

    private var harmonyPanel: some View {
        return ScrollView {
            VStack(spacing: 16) {
                baseColorSection
                ruleSection

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("生成的配色（5 色）")
                            .font(.headline)
                        Spacer(minLength: 0)
                        Button {
                            favoriteName = ""
                            showSaveAlert = true
                        } label: {
                            Label("收藏", systemImage: "bookmark")
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                    }

                    LazyVGrid(columns: gridColumns, spacing: 12) {
                        ForEach(core.generatedColors) { color in
                            ColorHarmonySwatch(color: color, caption: caption(for: color))
                        }
                    }
                }
            }
            .padding()
        }
    }

    private var baseColorSection: some View {
        return VStack(alignment: .leading, spacing: 8) {
            Text("基色")
                .font(.headline)

            HStack(spacing: 12) {
                ColorPicker("选择基色", selection: colorBinding(for: $core.baseColor))
                    .labelsHidden()

                VStack(alignment: .leading, spacing: 2) {
                    Text(ColorHarmonyMath.hex(core.baseColor))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Text(ColorHarmonyMath.hslString(core.baseColor))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                RoundedRectangle(cornerRadius: 8)
                    .fill(core.baseColor.swiftUIColor)
                    .frame(width: 44, height: 44)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
        }
    }

    private var ruleSection: some View {
        return VStack(alignment: .leading, spacing: 8) {
            Text("配色规则")
                .font(.headline)

            Picker("规则", selection: ruleBinding) {
                ForEach(ColorHarmonyRule.allCases) { rule in
                    Text(rule.displayName).tag(rule)
                }
            }
            .pickerStyle(.menu)

            Text(core.selectedRule.ruleDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// 色卡角标：第一个为基色，其余按生成顺序编号。
    private func caption(for color: ColorHarmonyColor) -> String {
        let index = core.generatedColors.firstIndex(of: color) ?? 0
        return index == 0 ? "基色" : "色 \(index + 1)"
    }

    // MARK: - 格式转换

    private var converterPanel: some View {
        return ScrollView {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("输入颜色")
                        .font(.headline)

                    Picker("输入格式", selection: $converterFormat) {
                        Text("HEX").tag(0)
                        Text("RGB").tag(1)
                        Text("HSL").tag(2)
                    }
                    .pickerStyle(.segmented)

                    TextField(placeholderForFormat(converterFormat), text: $converterInput)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()

                    Text("支持 #RRGGBB / rgb(r,g,b) / hsl(h,s%,l%)，也可直接输入数字")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let color = parsedColor {
                    VStack(spacing: 12) {
                        ColorHarmonySwatch(color: color, caption: "解析结果")
                        conversionRow(title: "HEX", value: ColorHarmonyMath.hex(color))
                        conversionRow(title: "RGB", value: ColorHarmonyMath.rgbString(color))
                        conversionRow(title: "HSL", value: ColorHarmonyMath.hslString(color))
                    }
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle")
                        Text("无法解析输入，请检查格式或数值范围")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                }
            }
            .padding()
        }
    }

    /// 根据当前输入格式解析颜色，失败返回 nil。
    private var parsedColor: ColorHarmonyColor? {
        switch converterFormat {
        case 0:
            return ColorHarmonyMath.parseHex(converterInput)
        case 1:
            return ColorHarmonyMath.parseRGB(converterInput)
        default:
            return ColorHarmonyMath.parseHSL(converterInput)
        }
    }

    private func placeholderForFormat(_ format: Int) -> String {
        switch format {
        case 0: return "#4A7CFF"
        case 1: return "74, 124, 255"
        default: return "218, 60, 65"
        }
    }

    private func conversionRow(title: String, value: String) -> some View {
        return HStack(spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .frame(width: 40, alignment: .leading)

            Text(value)
                .font(.subheadline)
                .monospacedDigit()
                .textSelection(.enabled)

            Spacer(minLength: 0)

            Button {
                UIPasteboard.general.string = value
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.secondarySystemBackground)))
    }

    // MARK: - 对比度检测

    private var contrastPanel: some View {
        let result = ColorHarmonyMath.contrast(foreground: foregroundColor, background: backgroundColor)
        return ScrollView {
            VStack(spacing: 16) {
                colorPickerRow(title: "前景色", color: $foregroundColor)
                colorPickerRow(title: "背景色", color: $backgroundColor)

                VStack(spacing: 10) {
                    Text("WCAG 对比度")
                        .font(.headline)

                    Text(result.ratioText)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()

                    HStack(spacing: 12) {
                        gradeBadge(title: "正文", grade: result.normalGrade)
                        gradeBadge(title: "大字", grade: result.largeGrade)
                    }

                    Text("正文：AA ≥ 4.5:1，AAA ≥ 7:1；大字：AA ≥ 3:1，AAA ≥ 4.5:1")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))

                VStack(spacing: 8) {
                    Text("正文文字预览 Aa 中文")
                        .font(.body)
                    Text("大号文字预览 24pt")
                        .font(.system(size: 24, weight: .bold))
                }
                .frame(maxWidth: .infinity, minHeight: 120)
                .foregroundStyle(foregroundColor.swiftUIColor)
                .background(backgroundColor.swiftUIColor)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding()
        }
    }

    private func colorPickerRow(title: String, color: Binding<ColorHarmonyColor>) -> some View {
        return HStack(spacing: 12) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .frame(width: 64, alignment: .leading)

            ColorPicker(title, selection: colorBinding(for: color))
                .labelsHidden()

            Spacer(minLength: 0)

            RoundedRectangle(cornerRadius: 8)
                .fill(color.wrappedValue.swiftUIColor)
                .frame(width: 44, height: 44)

            VStack(alignment: .trailing, spacing: 2) {
                Text(ColorHarmonyMath.hex(color.wrappedValue))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                Text(ColorHarmonyMath.rgbString(color.wrappedValue))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
    }

    private func gradeBadge(title: String, grade: ColorHarmonyContrastGrade) -> some View {
        return VStack(spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(grade.rawValue)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(grade == .fail ? Color.red : Color.green)
        }
        .frame(maxWidth: .infinity)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemBackground)))
    }

    // MARK: - 收藏与导出

    private var favoritesPanel: some View {
        return VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    prepareExport(kind: .json)
                } label: {
                    Label("导出 JSON", systemImage: "curlybraces")
                }
                .buttonStyle(.bordered)

                Button {
                    prepareExport(kind: .css)
                } label: {
                    Label("导出 CSS", systemImage: "number")
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal)

            if core.store.favorites.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "bookmark.slash")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("还没有收藏的配色方案")
                        .font(.headline)
                    Text("在“配色”页选择基色与规则后点击“收藏”")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(core.store.favorites) { scheme in
                        favoriteRow(scheme)
                    }
                    .onDelete { indexSet in
                        let ids = indexSet.compactMap { index -> UUID? in
                            guard index < core.store.favorites.count else { return nil }
                            return core.store.favorites[index].id
                        }
                        for id in ids {
                            core.deleteFavorite(id: id)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func favoriteRow(_ scheme: ColorHarmonyScheme) -> some View {
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(scheme.name)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Text(scheme.rule.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 4) {
                ForEach(scheme.colorsHex, id: \.self) { hexText in
                    if let color = ColorHarmonyMath.parseHex(hexText) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(color.swiftUIColor)
                            .frame(height: 28)
                    }
                }
            }

            Text("基色 \(scheme.baseHex)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func prepareExport(kind: ExportKind) {
        switch kind {
        case .json:
            exportTitle = "配色方案 JSON"
            exportText = core.exportJSON()
        case .css:
            exportTitle = "CSS 变量"
            exportText = core.exportCSS()
        }
        showExportSheet = true
    }

    private var exportSheet: some View {
        return NavigationStack {
            VStack(spacing: 12) {
                Text(exportText)
                    .font(.footnote)
                    .monospacedDigit()
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding()

                Button {
                    UIPasteboard.general.string = exportText
                } label: {
                    Label("复制全部文本", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
                .padding(.bottom, 16)
            }
            .navigationTitle(exportTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        showExportSheet = false
                    }
                }
            }
        }
    }
}
