import Foundation
import SwiftUI
import UIKit

// MARK: - 颜色工具

/// 自包含的十六进制颜色初始化，避免依赖工程内自定义类型。
extension Color {
    init(wc_hex: String) {
        let cleaned = wc_hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

// MARK: - 结果展示模式

/// 词云视图与词频列表的切换项。
enum WordCloudDisplayMode: Int {
    case cloud = 0
    case list = 1
}

// MARK: - 主视图

/// 词云生成器入口，可无参初始化：WordCloudStudioView()。
struct WordCloudStudioView: View {
    @StateObject private var core = WordCloudStudioCore()
    @State private var displayMode: WordCloudDisplayMode = .cloud
    @State private var showingExport = false
    @State private var svgText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    inputSection
                    Divider()
                    configSection
                    Divider()
                    resultSection
                }
                .padding()
            }
            .navigationTitle("词云生成器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        svgText = core.exportSVG()
                        showingExport = true
                    } label: {
                        Label("导出", systemImage: "square.and.arrow.up")
                    }
                    .disabled(core.layout.isEmpty)
                }
            }
            .sheet(isPresented: $showingExport) {
                exportSheet
            }
        }
    }

    // MARK: 输入区

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("输入文本").font(.headline)
            TextEditor(text: $core.inputText)
                .frame(height: 120)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                )
            HStack(spacing: 10) {
                Button {
                    core.analyze()
                } label: {
                    Label("生成词云", systemImage: "wand.and.stars")
                }
                .buttonStyle(.borderedProminent)
                .disabled(core.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("清空") {
                    core.clearAll()
                }
                .buttonStyle(.bordered)

                Spacer(minLength: 0)
            }
            Text("共解析 \(core.words.count) 个词条")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 配置区

    private var configSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("配置").font(.headline)

            HStack {
                Text("显示词数")
                Spacer()
                Text("\(core.config.maxWords)")
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { Double(core.config.maxWords) },
                set: { core.updateMaxWords(Int($0)) }
            ), in: 5...120, step: 1)

            Picker("配色方案", selection: Binding(
                get: { core.config.colorScheme },
                set: { core.updateColorScheme($0) }
            )) {
                ForEach(WordCloudColorScheme.allCases) { scheme in
                    Text(scheme.displayName).tag(scheme)
                }
            }

            Toggle("词云中显示词频", isOn: Binding(
                get: { core.config.showFrequency },
                set: { core.updateShowFrequency($0) }
            ))

            Stepper("最小字号 \(Int(core.config.minFontSize))", value: Binding(
                get: { Double(core.config.minFontSize) },
                set: { core.updateMinFontSize(CGFloat($0)) }
            ), in: 8...30)

            Stepper("最大字号 \(Int(core.config.maxFontSize))", value: Binding(
                get: { Double(core.config.maxFontSize) },
                set: { core.updateMaxFontSize(CGFloat($0)) }
            ), in: 24...72)
        }
    }

    // MARK: 结果区

    @ViewBuilder
    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("结果").font(.headline)
                Spacer()
                Picker("", selection: $displayMode) {
                    Text("词云").tag(WordCloudDisplayMode.cloud)
                    Text("列表").tag(WordCloudDisplayMode.list)
                }
                .pickerStyle(.segmented)
                .frame(width: 160)
            }

            if core.layout.isEmpty {
                emptyResult
            } else if displayMode == .cloud {
                cloudView
            } else {
                frequencyListView
            }
        }
    }

    /// 词云渲染：按逻辑画布等比缩放，用 ZStack + Text 绝对定位（不在 Canvas 内绘制文字）。
    private var cloudView: some View {
        GeometryReader { geo in
            let scale = geo.size.width / WordCloudLayoutMetrics.canvasWidth
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(uiColor: .secondarySystemBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.gray.opacity(0.25), lineWidth: 1)
                    )
                ForEach(core.layout) { item in
                    Text(wordLabel(item))
                        .font(.system(size: item.fontSize * scale, weight: .semibold))
                        .foregroundColor(Color(wc_hex: item.colorHex))
                        .lineLimit(1)
                        .fixedSize()
                        .position(x: item.x * scale, y: item.y * scale)
                }
            }
            .frame(width: geo.size.width,
                   height: WordCloudLayoutMetrics.canvasHeight * scale)
        }
        .aspectRatio(WordCloudLayoutMetrics.canvasWidth / WordCloudLayoutMetrics.canvasHeight,
                     contentMode: .fit)
    }

    /// 词频列表：显示词条、相对频次条与次数。
    private var frequencyListView: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(core.words.prefix(core.config.maxWords))) { item in
                frequencyRow(item)
            }
        }
    }

    /// 单行词频条目。
    private func frequencyRow(_ item: WordFrequency) -> some View {
        let maxCount = core.words.first?.count ?? 1
        let ratio = maxCount == 0 ? 0.0 : Double(item.count) / Double(maxCount)
        return HStack(spacing: 8) {
            Text(item.word)
                .font(.body)
                .lineLimit(1)
            Spacer(minLength: 4)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.gray.opacity(0.15))
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: geo.size.width * CGFloat(ratio))
                }
            }
            .frame(width: 90, height: 8)
            Text("\(item.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }

    /// 空结果占位视图。
    private var emptyResult: some View {
        VStack(spacing: 8) {
            Image(systemName: "cloud.fill")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("输入文本并点击“生成词云”")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    /// 根据配置决定词云中是否附带词频数字。
    private func wordLabel(_ item: WordCloudWord) -> String {
        if core.config.showFrequency {
            return "\(item.word) \(item.count)"
        }
        return item.word
    }

    // MARK: 导出

    /// 导出面板：展示序列化后的 SVG 文本，并可复制到剪贴板。
    private var exportSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("已生成 SVG（文字位置与字号已序列化）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: .constant(svgText))
                    .font(.system(size: 11, design: .monospaced))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                    )
                Button {
                    UIPasteboard.general.string = svgText
                } label: {
                    Label("复制 SVG 到剪贴板", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle("导出 SVG")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        showingExport = false
                    }
                }
            }
        }
    }
}
