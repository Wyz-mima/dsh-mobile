//
//  LocalInferenceEngine.swift
//  DSHMobile · 端侧推理引擎统一抽象层（引擎无关）
//
//  设计原则：
//  - 不做"芯片检测"伪优化。iOS App 只跑 A/M 系列，llama.cpp/MLX 自身按 Metal+NEON 适配。
//  - 真正的优化旋钮集中在 InferenceConfig（GPU 卸载层数/量化/KV cache/flash attention/线程/上下文）。
//  - 具体引擎（llama.cpp SPM / MLX / Core ML）只需实现 LocalInferenceEngine 协议即可接入。
//  - Swift 5.9 / iOS 17+，仅 Foundation，actor 隔离保证并发安全。
//

import Foundation

// MARK: - 优化配置（真正能影响 tok/s 的旋钮）

/// 端侧推理优化配置
struct InferenceConfig: Codable, Hashable {
    /// Metal GPU 卸载层数。0=纯 CPU；99=全部卸载。
    /// Apple UMA 架构全卸载不会因 Metal 本身变慢（无 PCIe 拷贝）；
    /// 真正约束是"权重+KV 不超内存"，超了应降 contextSize 或换更小量化，而不是降层数。
    var gpuLayers: Int = 99

    /// CPU 线程数。A 系列大核优先，一般设 = 性能核数量（A14=4 大核+4 小核 → 4~6）；M 系列 8。
    var threads: Int = 4

    /// 上下文窗口 token 数。越大越吃内存，端侧建议 2048~4096。
    var contextSize: Int = 4096

    /// KV cache 量化：true 用 q8_0（省一半显存，速度略降），false 用 f16。
    var kvCacheQuantized: Bool = true

    /// Flash Attention：llama.cpp 支持，长上下文下明显加速且省内存。
    var flashAttention: Bool = true

    /// 采样参数
    var temperature: Float = 0.7
    var topP: Float = 0.9
    var topK: Int = 40
    var repeatPenalty: Float = 1.1
    var maxTokens: Int = 512

    /// 模型量化档位（用于 UI 展示与建议，实际由 GGUF 文件决定）
    enum Quantization: String, Codable, CaseIterable, Identifiable {
        case q4km = "Q4_K_M"     // 质量/体积平衡，7B 约 4.5GB
        case q8 = "Q8_0"         // 高质量，体积大
        case iq = "IQ 系列"       // 极致低比特，质量好但解码慢
        case bonsai1bit = "1-bit"   // PrismML Bonsai，27B 压到 3.9GB
        case ternary = "Ternary"    // Q2_0，27B 约 5.9GB
        var id: String { rawValue }
    }
    var quantization: Quantization = .q4km

    /// 预设：按设备内存自动给一套稳妥参数（非芯片检测，仅按可用内存）
    /// 原则：Apple UMA 全卸载不降速；内存不够时降 contextSize + 换小量化，而非降层数。
    static func recommended(availableMemoryGB: Int) -> InferenceConfig {
        var c = InferenceConfig()
        c.gpuLayers = 99          // UMA 全卸载，Metal 无 PCIe 拷贝不降速
        c.flashAttention = true   // 常开：prefill 更快、省显存，且是 KV 量化的前提
        if availableMemoryGB <= 4 {
            // iPhone 12/12 Pro 等 4GB：只能跑 1B~3B Q4。降上下文 + KV 量化避免 Jetsam 杀进程
            c.threads = 2         // 全卸载下线程只做调度；2 个性能核足够，E 核反而拖慢
            c.contextSize = 2048
            c.kvCacheQuantized = true
        } else if availableMemoryGB <= 8 {
            // iPhone 15 Pro / 16 等 8GB：3B 甜点，7B Q4 勉强。全卸载 + 常规上下文
            c.threads = 2         // A17 Pro (2P+4E) 设 2（P 核数），不是 6
            c.contextSize = 4096
            c.kvCacheQuantized = true  // 须配 flashAttention
        } else {
            // M 系列 Mac / iPad Pro：7B~70B 按内存。全卸载 + 大上下文
            c.threads = 8
            c.contextSize = 8192
            c.kvCacheQuantized = false
        }
        return c
    }
}

// MARK: - 引擎统一接口

/// 端侧推理引擎协议。任何引擎（llama.cpp / MLX / Core ML）遵循此协议即可接入 App。
protocol LocalInferenceEngine: Actor {
    /// 引擎名称（UI 展示）
    var name: String { get async }
    /// 是否已加载模型
    var isLoaded: Bool { get async }
    /// 加载 GGUF/模型文件
    func load(modelPath: String, config: InferenceConfig) async throws
    /// 卸载释放内存
    func unload() async
    /// 流式生成。逐 token 回调；返回完整文本。
    func generate(prompt: String, onToken: @escaping (String) -> Void) async throws -> String
    /// 当前配置
    var config: InferenceConfig { get async }
}

// MARK: - 设备内存探测（仅按 RAM 给配置，不检测芯片型号）

enum DeviceMemory {
    /// 返回设备物理内存 GB（整数近似）。仅用于选稳妥配置，不是芯片型号检测。
    static func totalGB() -> Int {
        // ProcessInfo.processInfo.physicalMemory 在 iOS 上可用，返回物理内存字节数
        let bytes = ProcessInfo.processInfo.physicalMemory
        return max(1, Int(bytes / (1024 * 1024 * 1024)))
    }
}
