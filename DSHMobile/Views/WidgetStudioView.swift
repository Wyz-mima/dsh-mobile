//
//  WidgetStudioView.swift
//  DSHMobile — 小组件设计器主界面（可被 .sheet 呈现）
//
//  入口类型：WidgetStudioView
//  用法： .sheet(isPresented: $show) { WidgetStudioView() }
//

import SwiftUI
import UIKit

// MARK: - 通用卡片容器

struct WidgetStudioCard<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - 主视图

struct WidgetStudioView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var config = WidgetStudioConfiguration()
    @State private var showExport = false
    @State private var showDeepLink = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    WidgetStudioCard(title: "尺寸与实时预览") {
                        Picker("尺寸", selection: $config.size) {
                            ForEach(WidgetStudioSize.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)

                        ZStack {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .fill(Color.secondary.opacity(0.10))
                            WidgetStudioWidgetFace(config: config)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 380)
                        .padding(.vertical, 4)

                        Text("仿真预览 · 非系统真实渲染")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)

                        Button {
                            showDeepLink = true
                        } label: {
                            Label("模拟点击小组件", systemImage: "cursorarrow.click")
                        }
                        .buttonStyle(.bordered)
                    }

                    WidgetStudioCard(title: "主题配色") {
                        HStack(spacing: 10) {
                            ForEach(WidgetStudioTheme.allCases) { theme in
                                Button {
                                    config.theme = theme
                                    config.useCustomAccent = false
                                } label: {
                                    Circle()
                                        .fill(theme.color)
                                        .frame(width: 28, height: 28)
                                        .overlay {
                                            if config.theme == theme && !config.useCustomAccent {
                                                Circle().stroke(Color.primary, lineWidth: 2)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(theme.rawValue)
                            }
                        }
                        Toggle("使用自定义强调色", isOn: $config.useCustomAccent)
                        if config.useCustomAccent {
                            ColorPicker("强调色", selection: $config.customAccent)
                        }
                        Toggle("材质背景", isOn: $config.useMaterial)
                    }

                    WidgetStudioCard(title: "显示内容") {
                        TextField("标题", text: $config.title)
                            .textFieldStyle(.roundedBorder)
                        TextField("摘要", text: $config.summary)
                            .textFieldStyle(.roundedBorder)
                        TextField("角标", text: $config.badge)
                            .textFieldStyle(.roundedBorder)
                        HStack {
                            Text("进度").font(.caption)
                            Spacer(minLength: 8)
                            Text("\(Int(config.progress * 100))%")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $config.progress, in: 0...1, step: 0.01)

                        Divider()
                        ForEach(WidgetStudioField.allCases) { field in
                            Toggle(field.rawValue, isOn: Binding(
                                get: { config.has(field) },
                                set: { enabled in
                                    if enabled {
                                        config.fields.insert(field)
                                    } else {
                                        config.fields.remove(field)
                                    }
                                }
                            ))
                        }
                    }

                    WidgetStudioCard(title: "刷新与跳转") {
                        Picker("刷新频率", selection: $config.refresh) {
                            ForEach(WidgetStudioRefresh.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                        TextField("深链地址", text: $config.deepLink)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                    }

                    WidgetStudioCard(title: "配置导出") {
                        Button {
                            showExport = true
                        } label: {
                            Label("查看配置 JSON", systemImage: "curlybraces")
                        }
                        .buttonStyle(.borderedProminent)
                        Text("导出的 JSON 为纯配置描述，仅供将来真 Widget 接入时参考。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationTitle("小组件设计器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showExport) {
                WidgetStudioExportSheet(text: WidgetStudioConfiguration.exportJSON(config))
            }
            .sheet(isPresented: $showDeepLink) {
                WidgetStudioDeepLinkSheet(url: config.deepLink)
            }
        }
    }
}

// MARK: - JSON 导出面板

struct WidgetStudioExportSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("配置 JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("复制") {
                        UIPasteboard.general.string = text
                    }
                }
            }
        }
    }
}

// MARK: - 深链模拟面板

struct WidgetStudioDeepLinkSheet: View {
    let url: String
    @State private var result = "尚未模拟打开"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 44))
                    .foregroundStyle(Color.accentColor)
                Text("模拟点击小组件").font(.title3.weight(.semibold))
                Text(url)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Text(result)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    if URL(string: url) == nil {
                        result = "链接格式无效，请检查地址"
                    } else {
                        result = "已生成跳转请求（演示环境不会真正打开 App）"
                    }
                } label: {
                    Label("模拟打开", systemImage: "paperplane")
                }
                .buttonStyle(.borderedProminent)
                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle("深链模拟")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
