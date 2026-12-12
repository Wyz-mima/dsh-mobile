//
//  LocalInferenceView.swift
//  DSHMobile · 端侧推理引擎配置面板
//  真正的优化旋钮：GPU 卸载层数 / 量化 / KV cache / Flash Attention / 线程 / 上下文
//  不做芯片型号检测。Swift 5.9 / iOS 17+
//

import SwiftUI

struct LocalInferenceView: View {
    @State private var cfg = InferenceConfig.recommended(availableMemoryGB: DeviceMemory.totalGB())
    @State private var modelPath = ""
    @State private var isLoaded = false
    @State private var statusText = "未加载模型"
    @State private var showAdvanced = false
    @State private var engine = LlamaEngine()

    private let memGB = DeviceMemory.totalGB()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("端侧推理引擎", systemImage: "cpu")
                        .font(.headline)
                    Text("本机内存约 \(memGB) GB，已按内存自动推荐稳妥参数。Apple 设备统一走 Metal + NEON 加速，无需手动选芯片。")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("模型") {
                    TextField("GGUF 模型文件名（在 文件/Models 目录）", text: $modelPath)
                        .textFieldStyle(.roundedBorder)
                        .autocapitalization(.none)
                    HStack {
                        Button(isLoaded ? "卸载模型" : "加载模型") {
                            Task {
                                if isLoaded {
                                    await engine.unload()
                                    isLoaded = false
                                    statusText = "已卸载"
                                } else {
                                    guard !modelPath.isEmpty else {
                                        statusText = "请先填模型文件名"
                                        return
                                    }
                                    statusText = "加载中…"
                                    do {
                                        // 模型在 App 沙盒 Documents/Models 目录
                                        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                                        let path = dir.appendingPathComponent("Models").appendingPathComponent(modelPath).path
                                        try await engine.load(modelPath: path, config: cfg)
                                        isLoaded = true
                                        statusText = "已加载 · Metal 加速"
                                    } catch {
                                        statusText = "加载失败：\(error.localizedDescription)"
                                    }
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        Spacer()
                        Text(statusText).font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("核心优化参数") {
                    Stepper("Metal GPU 卸载层数：\(cfg.gpuLayers >= 99 ? "全部" : String(cfg.gpuLayers))",
                            value: $cfg.gpuLayers, in: 0...99)
                    Text("Apple UMA 全卸载不会因 Metal 变慢（无 PCIe 拷贝）。内存不够时降上下文/换小量化，别降层数。")
                        .font(.caption2).foregroundStyle(.secondary)

                    Picker("量化档位", selection: $cfg.quantization) {
                        ForEach(InferenceConfig.Quantization.allCases) { q in Text(q.rawValue).tag(q) }
                    }
                    Text("Bonsai 1-bit/ternary 必须用 PrismML fork 的 llama.cpp，stock 版会静默输出乱码；且仅 15 Pro+/8GB 以上适合。")
                        .font(.caption2).foregroundStyle(.secondary)

                    Stepper("CPU 线程：\(cfg.threads)", value: $cfg.threads, in: 1...8)
                    Stepper("上下文：\(cfg.contextSize)", value: $cfg.contextSize, in: 512...16384, step: 512)
                }

                Section("高级优化") {
                    Toggle("KV cache 量化 (q8_0)", isOn: $cfg.kvCacheQuantized)
                    Text("显存省一半，速度略降。内存紧张时推荐开启。")
                        .font(.caption2).foregroundStyle(.secondary)
                    Toggle("Flash Attention", isOn: $cfg.flashAttention)
                    Text("长上下文下明显加速且省内存。")
                        .font(.caption2).foregroundStyle(.secondary)
                    Toggle("显示采样参数", isOn: $showAdvanced)
                    if showAdvanced {
                        Slider(value: $cfg.temperature, in: 0...2) { Text("温度 \(String(format: "%.1f", cfg.temperature))") }
                        Slider(value: $cfg.topP, in: 0...1) { Text("top-p \(String(format: "%.2f", cfg.topP))") }
                        Stepper("最大生成 token：\(cfg.maxTokens)", value: $cfg.maxTokens, in: 64...4096, step: 64)
                    }
                }

                Section("引擎状态") {
                    HStack {
                        Image(systemName: isLoaded ? "checkmark.circle.fill" : "wrench.and.screwdriver")
                            .foregroundStyle(isLoaded ? .green : .orange)
                        Text("llama.cpp (Metal+NEON)")
                        Spacer()
                        Text(isLoaded ? "运行中" : "待加载").font(.caption).foregroundStyle(.secondary)
                    }
                    Text("已接入 llama.cpp 官方 XCFramework（Metal GPU + NEON CPU）。优化已生效：全卸载 / Flash Attention / KV q8_0 / batch 2048。模型需自行导入到 文件 App 的 Models 目录。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("端侧推理")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
