//  LiveCaptionsView.swift
//  DSHMobile · 实时双语字幕界面（可独立 .sheet 呈现）
//
//  视图拆成小的 @ViewBuilder / 子视图，避免大型 body 触发类型检查超时；
//  无 iOS 26 API，不触碰玻璃效果；文案全中文。

import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 主视图

struct LiveCaptionsView: View {
    /// 注入翻译闭包；不传时译文显示占位文案。
    var translator: ((String) -> String)? = nil

    @StateObject private var engine = CaptionEngine()
    @State private var style = CaptionStyle()
    @State private var showingSettings = false
    @State private var showingExport = false
    @State private var exportText = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                CaptionStageView(engine: engine, style: style)
                Divider()
                controlBar
                CaptionHistoryView(engine: engine, style: style)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("实时双语字幕")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showingSettings) {
                CaptionSettingsView(style: $style)
            }
            .fileExporter(isPresented: $showingExport,
                          document: CaptionDocument(text: exportText),
                          contentType: .plainText,
                          defaultFilename: "实时字幕.srt") { _ in }
            .onAppear { engine.translator = translator }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button("完成") {
                engine.stop()
                dismiss()
            }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
        }
    }

    private var controlBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    Task { await engine.start() }
                } label: {
                    Label("开始识别", systemImage: "mic.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(engine.isRunning)

                Button {
                    engine.stop()
                } label: {
                    Label("停止", systemImage: "stop.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!engine.isRunning)
            }

            HStack(spacing: 12) {
                Button("导出 SRT") {
                    exportText = engine.srtText
                    showingExport = !exportText.isEmpty
                }
                .buttonStyle(.bordered)
                .disabled(engine.lines.isEmpty)

                Button("清空历史", role: .destructive) {
                    engine.clearHistory()
                }
                .buttonStyle(.bordered)
                .disabled(engine.lines.isEmpty)
            }

            if !engine.errorMessage.isEmpty {
                Text(engine.errorMessage)
                    .font(.footnote)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: - 字幕舞台

private struct CaptionStageView: View {
    @ObservedObject var engine: CaptionEngine
    let style: CaptionStyle

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 18)
                .fill(Color.black.opacity(0.9))

            statusBadge
                .padding(12)

            VStack(spacing: 8) {
                if style.position != .top { Spacer(minLength: 0) }
                captionBlock
                if style.position != .bottom { Spacer(minLength: 0) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 44)
        }
        .frame(height: 230)
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var statusBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(engine.isRunning ? Color.green : Color.gray)
                .frame(width: 8, height: 8)
            Text(engine.isRunning ? "正在聆听…" : "已停止")
                .font(.caption.weight(.semibold))
        }
        .foregroundColor(.white.opacity(0.85))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.white.opacity(0.12)))
    }

    private var captionBlock: some View {
        VStack(spacing: 8) {
            Text(originalText)
                .font(.system(size: style.fontSize, weight: .semibold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if style.showTranslation {
                Text(translationText)
                    .font(.system(size: max(12, style.fontSize - 6)))
                    .foregroundColor(.cyan)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.vertical, style.showBackground ? 10 : 0)
        .background(backgroundView)
    }

    @ViewBuilder
    private var backgroundView: some View {
        if style.showBackground {
            RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.10))
        } else {
            Color.clear
        }
    }

    private var originalText: String {
        if !engine.liveText.isEmpty { return engine.liveText }
        if let last = engine.lines.last { return last.original }
        return "点击「开始识别」后，这里会显示实时字幕"
    }

    private var translationText: String {
        if !engine.liveText.isEmpty {
            return engine.translationPreview(for: engine.liveText)
        }
        if let last = engine.lines.last {
            return engine.translationText(for: last)
        }
        return "译文对照"
    }
}

// MARK: - 历史列表

private struct CaptionHistoryView: View {
    @ObservedObject var engine: CaptionEngine
    let style: CaptionStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("字幕历史").font(.headline)
                Spacer()
                Text("\(engine.lines.count) 条")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            if engine.lines.isEmpty {
                Text("还没有识别记录")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
            } else {
                List {
                    ForEach(engine.lines) { line in
                        CaptionHistoryRow(line: line, style: style)
                    }
                    .onDelete { offsets in
                        engine.remove(at: offsets)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }
}

private struct CaptionHistoryRow: View {
    let line: CaptionLine
    let style: CaptionStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(CaptionSRT.stamp(line.start))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
            Text(line.original)
                .font(.body)
            if style.showTranslation {
                Text(line.translation ?? "（译文占位，可注入翻译器）")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}

// MARK: - 样式设置

private struct CaptionSettingsView: View {
    @Binding var style: CaptionStyle
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("字幕外观") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("字号")
                            Spacer()
                            Text("\(Int(style.fontSize)) pt")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $style.fontSize, in: 14...36, step: 1)
                    }
                    Toggle("显示背景", isOn: $style.showBackground)
                    Toggle("显示译文对照", isOn: $style.showTranslation)
                }

                Section("字幕位置") {
                    Picker("位置", selection: $style.position) {
                        ForEach(CaptionPosition.allCases) { position in
                            Text(position.label).tag(position)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Text("译文默认显示占位文案。接入翻译器时传入 (String) -> String 闭包，即可显示对照译文。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("字幕样式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

#Preview {
    LiveCaptionsView { text in "译文：\(text)" }
}
