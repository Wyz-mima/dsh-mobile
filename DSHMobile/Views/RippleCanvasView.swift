//
//  RippleCanvasView.swift
//  DSHMobile — RippleCanvas 模块
//
//  独立可运行的涟漪物理交互画布：Canvas + TimelineView 连续场渲染 + 实时调参面板。
//  兼容 Swift 5.9 / iOS 17+ / Xcode 16.4（iPhoneOS18.5 SDK）。
//

import SwiftUI
import Foundation
import UIKit

struct RippleCanvasView: View {
    @StateObject private var store = RippleCanvasStore()
    @State private var showPresets = false
    @State private var showExport = false
    @State private var exportedImage: UIImage?
    @State private var newPresetName = ""

    var body: some View {
        VStack(spacing: 14) {
            canvasSection
            controlSection
        }
        .padding(16)
        .background(Color(uiColor: UIColor.systemGroupedBackground))
        .sheet(isPresented: $showPresets) { presetSheet }
        .sheet(isPresented: $showExport) { exportSheet }
    }

    // MARK: - 画布

    private var canvasSection: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(Color(uiColor: UIColor(red: 0.04, green: 0.05, blue: 0.09, alpha: 1)))

                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        store.render(in: context, size: size, date: timeline.date)
                    }
                }

                // 透明手势层：拖拽生成涟漪 / 单击生成 / 双击清空 / 长按暂停。
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { store.handleDragChange(at: $0.location) }
                            .onEnded { store.handleDragEnd(at: $0.location, translation: $0.translation) }

                    )
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.55)
                            .onChanged { store.isLongPressing = $0 }
                            .onEnded { _ in
                                store.isLongPressing = false
                                store.togglePauseFromLongPress()
                            }
                    )
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            }
            .overlay(alignment: .top) {
                HStack(spacing: 8) {
                    statusBadge
                    Spacer()
                    if store.isPaused {
                        Label("已暂停", systemImage: "pause.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.yellow)
                    }
                    if store.rainEnabled {
                        Label("雨滴", systemImage: "cloud.rain.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.cyan)
                    }
                }
                .padding(10)
            }
            .onAppear { store.canvasSize = geo.size }
            .onChange(of: geo.size) { newSize in
                store.canvasSize = newSize
            }
        }
        .frame(height: 380)
    }

    @ViewBuilder
    private var statusBadge: some View {
        if let message = store.statusMessage {
            Text(message)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial, in: Capsule())
                .transition(.opacity)
        }
    }

    // MARK: - 控制面板

    private var controlSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("物理参数")
                .font(.headline)

            sliderRow(
                title: "波速",
                value: Binding(get: { store.params.waveSpeed }, set: { store.params.waveSpeed = $0 }),
                range: 40...320,
                format: "%.0f pt/s"
            )
            sliderRow(
                title: "衰减",
                value: Binding(get: { store.params.decay }, set: { store.params.decay = $0 }),
                range: 0.2...2.5,
                format: "%.2f"
            )
            sliderRow(
                title: "线宽",
                value: Binding(get: { store.params.lineWidth }, set: { store.params.lineWidth = $0 }),
                range: 0.5...8,
                format: "%.1f pt"
            )
            sliderRow(
                title: "最大半径",
                value: Binding(get: { store.params.maxRadius }, set: { store.params.maxRadius = $0 }),
                range: 120...900,
                format: "%.0f pt"
            )
            sliderRow(
                title: "同心环数",
                value: Binding(
                    get: { Double(store.params.ringCount) },
                    set: { store.params.ringCount = Int($0) }
                ),
                range: 1...6,
                format: "%.0f"
            )
            sliderRow(
                title: "雨滴频率",
                value: Binding(get: { store.params.rainRate }, set: { store.params.rainRate = $0 }),
                range: 0.5...8,
                format: "%.1f /s"
            )

            themePicker

            Toggle("雨滴模式（自动随机落点）", isOn: Binding(
                get: { store.rainEnabled },
                set: { store.setRain($0) }
            ))
            Toggle("涟漪碰撞淡出", isOn: Binding(
                get: { store.params.collisionFadeEnabled },
                set: { store.params.collisionFadeEnabled = $0 }
            ))

            HStack(spacing: 10) {
                Button { store.clearAll() } label: {
                    Label("清空", systemImage: "trash")
                }
                Button { store.togglePause() } label: {
                    Label(store.isPaused ? "继续" : "暂停",
                          systemImage: store.isPaused ? "play.fill" : "pause.fill")
                }
            }
            .buttonStyle(.bordered)

            HStack(spacing: 10) {
                Button { store.savePreset(name: "预设 \(store.presets.count + 1)") } label: {
                    Label("保存当前", systemImage: "square.and.arrow.down")
                }
                Button { showPresets = true } label: {
                    Label("预设", systemImage: "square.stack.3d.up")
                }
                Button { exportTapped() } label: {
                    Label("导出", systemImage: "square.and.arrow.up")
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.primary)
            }
            Slider(value: value, in: range)
        }
    }

    private var themePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("配色主题")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(0..<RippleCanvasTheme.count, id: \.self) { index in
                    Button {
                        store.params.themeIndex = index
                    } label: {
                        HStack(spacing: 3) {
                            ForEach(0..<RippleCanvasTheme.colors(for: index).count, id: \.self) { ci in
                                Circle()
                                    .fill(Color(uiColor: RippleCanvasTheme.colors(for: index)[ci]))
                                    .frame(width: 12, height: 12)
                            }
                        }
                        .padding(6)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(
                                    store.params.themeIndex == index ? Color.accentColor : Color.clear,
                                    lineWidth: 2
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 预设面板

    private var presetSheet: some View {
        NavigationStack {
            List {
                Section("新建预设") {
                    HStack {
                        TextField("预设名称", text: $newPresetName)
                        Button("保存") {
                            store.savePreset(name: newPresetName)
                            newPresetName = ""
                        }
                    }
                }
                Section("已有预设") {
                    if store.presets.isEmpty {
                        Text("暂无预设")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.presets) { preset in
                            HStack {
                                Button {
                                    store.applyPreset(preset)
                                    showPresets = false
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(preset.name)
                                        Text("波速 \(Int(preset.params.waveSpeed)) · \(RippleCanvasTheme.name(for: preset.params.themeIndex))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    store.deletePreset(id: preset.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            .navigationTitle("涟漪预设")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showPresets = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 导出面板

    private var exportSheet: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let image = exportedImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    Button {
                        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                        showExport = false
                    } label: {
                        Label("保存到相册", systemImage: "photo")
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Text("暂无图像")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("导出画面")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showExport = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func exportTapped() {
        exportedImage = store.exportImage()
        showExport = true
    }
}

// MARK: - 预览

struct RippleCanvasView_Previews: PreviewProvider {
    static var previews: some View {
        RippleCanvasView()
    }
}
