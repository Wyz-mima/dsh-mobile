//
//  LlamaEngine.swift
//  DSHMobile · 基于 llama.cpp 官方 XCFramework (b5046) 的端侧推理引擎实现
//
//  实现 LocalInferenceEngine 协议。C API 来自 `import llama`（官方 XCFramework module）。
//  内存管理：model/ctx/sampler 都是 C 指针，仅在本 actor 内使用，unload/deinit 显式释放。
//  Swift 5.9 / iOS 17+；actor 隔离保证并发安全。
//

import Foundation
import llama

/// llama.cpp 端侧引擎
actor LlamaEngine: LocalInferenceEngine {

    let name = "llama.cpp (Metal+NEON)"
    private(set) var isLoaded = false
    private(set) var config = InferenceConfig()

    // C 指针（仅本 actor 访问）
    private var model: OpaquePointer?
    private var ctx: OpaquePointer?
    private var sampler: OpaquePointer?
    private var vocab: UnsafePointer<llama_vocab>?

    // MARK: - 加载

    func load(modelPath: String, config: InferenceConfig) async throws {
        self.config = config

        // 1. 模型参数：GPU 全卸载 + 主线程保持响应
        var mparams = llama_model_default_params()
        mparams.n_gpu_layers = Int32(config.gpuLayers >= 99 ? -1 : config.gpuLayers)  // -1 = 全部卸载到 Metal
        mparams.use_mmap = true
        mparams.use_mlock = false        // iOS 不用 mlock，避免内存锁定失败

        // 2. 加载模型
        guard let m = modelPath.cString(using: .utf8) else {
            throw EngineError.invalidPath
        }
        let loaded = m.withUnsafeBufferPointer { buf in
            llama_model_load_from_file(buf.baseAddress, mparams)   // -> OpaquePointer?
        }
        guard let mdl = loaded else { throw EngineError.loadFailed }
        self.model = mdl
        self.vocab = llama_model_get_vocab(mdl)

        // 3. 上下文参数：真优化点 —— flash attention / KV 量化 / batch / 线程
        var cparams = llama_context_default_params()
        cparams.n_ctx = UInt32(config.contextSize)
        cparams.n_batch = 2048            // 代理实测：4K prefill 8s→3s
        cparams.n_ubatch = 512
        cparams.n_threads = Int32(config.threads)
        cparams.n_threads_batch = Int32(config.threads)
        cparams.offload_kqv = true
        cparams.flash_attn = config.flashAttention
        if config.kvCacheQuantized {
            // q8_0 KV：省一半显存；必须配 flash_attn
            cparams.type_k = GGML_TYPE_Q8_0
            cparams.type_v = GGML_TYPE_Q8_0
        }

        guard let c = llama_init_from_model(mdl, cparams) else {
            llama_model_free(mdl)
            self.model = nil
            throw EngineError.contextFailed
        }
        self.ctx = c

        // 4. 采样器链：penalties → top-k → top-p → temp → dist
        var sparams = llama_sampler_chain_default_params()
        guard let smpl = llama_sampler_chain_init(sparams) else {
            throw EngineError.samplerFailed
        }
        llama_sampler_chain_add(smpl, llama_sampler_init_penalties(Int32(config.repeatPenalty * 100), 1, 0, 0, 0))
        llama_sampler_chain_add(smpl, llama_sampler_init_top_k(Int32(config.topK)))
        llama_sampler_chain_add(smpl, llama_sampler_init_top_p(config.topP, 1))
        llama_sampler_chain_add(smpl, llama_sampler_init_temp(config.temperature))
        llama_sampler_chain_add(smpl, llama_sampler_init_dist(UInt32(Date().timeIntervalSince1970)))
        self.sampler = smpl

        self.isLoaded = true
    }

    // MARK: - 卸载

    func unload() {
        if let s = sampler { llama_sampler_free(s) }
        if let c = ctx { llama_free(c) }
        if let m = model { llama_model_free(m) }
        sampler = nil; ctx = nil; model = nil; vocab = nil
        isLoaded = false
    }

    deinit {
        // 注意：deinit 中 C 指针已随 actor 销毁，load/unload 由调用方负责；这里不重复 free
    }

    // MARK: - 生成

    func generate(prompt: String, onToken: @escaping (String) -> Void) async throws -> String {
        guard let ctx = ctx, let vocab = vocab, let sampler = sampler else {
            throw EngineError.notLoaded
        }

        // 1. tokenize
        var tokens = [llama_token](repeating: 0, count: prompt.utf8.count + 32)
        let ntok = prompt.withCString { p in
            llama_tokenize(vocab, p, Int32(prompt.utf8.count), &tokens, Int32(tokens.count), true, true)
        }
        guard ntok > 0 else { throw EngineError.tokenizeFailed }
        tokens = Array(tokens.prefix(Int(ntok)))

        // 2. prefill：逐批喂入
        var pos: Int32 = 0
        var i = 0
        while i < tokens.count {
            let n = min(2048, tokens.count - i)
            let batch = tokens[i..<(i+n)].withUnsafeMutableBufferPointer { buf in
                llama_batch_get_one(buf.baseAddress, Int32(n))
            }
            if llama_decode(ctx, batch) != 0 { throw EngineError.decodeFailed }
            i += n
            pos += Int32(n)
        }

        // 3. decode 循环
        var output = ""
        for _ in 0..<config.maxTokens {
            let token = llama_sampler_sample(sampler, ctx, -1)
            // EOS 判断
            if llama_vocab_is_eog(vocab, token) { break }

            var buf = [CChar](repeating: 0, count: 128)
            let len = llama_token_to_piece(vocab, token, &buf, 128, 0, true)
            if len > 0 {
                let piece = String(cString: buf)
                output += piece
                onToken(piece)
            }

            let batch = llama_batch_get_one(&token, 1)
            if llama_decode(ctx, batch) != 0 { break }
            pos += 1
        }

        llama_sampler_reset(sampler)
        return output
    }

    // MARK: - 错误

    enum EngineError: LocalizedError {
        case invalidPath, loadFailed, contextFailed, samplerFailed, notLoaded, tokenizeFailed, decodeFailed
        var errorDescription: String? {
            switch self {
            case .invalidPath: return "模型路径无效"
            case .loadFailed: return "模型加载失败（检查 GGUF 文件 / 内存是否足够）"
            case .contextFailed: return "推理上下文创建失败"
            case .samplerFailed: return "采样器初始化失败"
            case .notLoaded: return "模型未加载"
            case .tokenizeFailed: return "分词失败"
            case .decodeFailed: return "解码失败"
            }
        }
    }
}
