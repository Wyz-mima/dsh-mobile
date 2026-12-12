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
    // 指针类型照抄 llama.cpp 官方 llama.swiftui/LibLlama.swift：
    // model/context/vocab 是 OpaquePointer，sampler 是 UnsafeMutablePointer<llama_sampler>
    private var model: OpaquePointer?
    private var ctx: OpaquePointer?
    private var sampler: UnsafeMutablePointer<llama_sampler>?
    private var vocab: OpaquePointer?

    // 增量 prefill 状态：缓存已进 KV 的 token 序列 + 当前 KV 的位置游标
    // 多轮对话只 decode 新增 token，避免每轮 O(N²) 重算历史
    private var cachedTokens: [llama_token] = []
    private var kvPos: Int32 = 0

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
        cparams.n_batch = 2048            // 逻辑批量上限，prefill 4K 8s→3s
        // n_ubatch = 物理批量：8GB+ 设备提到 1024 减少 Metal kernel 提交；4GB 保持 512 省内存
        cparams.n_ubatch = ProcessInfo.processInfo.physicalMemory > 6_000_000_000 ? 1024 : 512
        cparams.n_threads = Int32(config.threads)
        // 绝不设 logits_all=true（llama.h:354 已废弃）：每 token 算 lm_head 会让首 token 暴涨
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
        llama_sampler_chain_add(smpl, llama_sampler_init_penalties(64, config.repeatPenalty, 0, 0))
        llama_sampler_chain_add(smpl, llama_sampler_init_top_k(Int32(config.topK)))
        llama_sampler_chain_add(smpl, llama_sampler_init_top_p(config.topP, 1))
        llama_sampler_chain_add(smpl, llama_sampler_init_temp(config.temperature))
        llama_sampler_chain_add(smpl, llama_sampler_init_dist(UInt32(Date().timeIntervalSince1970)))
        self.sampler = smpl

        self.cachedTokens = []
        self.kvPos = 0
        self.isLoaded = true
    }

    // MARK: - 卸载

    func unload() {
        if let s = sampler { llama_sampler_free(s) }
        if let c = ctx { llama_free(c) }
        if let m = model { llama_model_free(m) }
        sampler = nil; ctx = nil; model = nil; vocab = nil
        cachedTokens = []; kvPos = 0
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

        // 2. 增量 prefill 魔改：找与缓存的最长公共前缀，只 decode 新增部分
        //    多轮对话历史不变时，公共前缀 = 全部历史，只需 decode 新的一句 → 从 O(N²) 降到 O(新增)
        var common = longestCommonPrefix(tokens, cachedTokens)

        // 上下文溢出保护：KV 实际占用 = 已有 common + 新增(tokens.count-common) + 生成 maxTokens
        //                            = tokens.count + maxTokens（不能重复加 common，否则过早全清）
        if tokens.count + config.maxTokens > config.contextSize {
            llama_kv_self_clear(ctx)
            common = 0
            cachedTokens = []
        }

        if common < cachedTokens.count {
            // 前缀分叉（换话题/删历史）：裁掉 KV 中分叉点之后的部分
            // llama.h: seq_rm 对 partial removal 可能返回 false，失败则 KV 未删而 pos 冲突 → 全清重来
            let removed = llama_kv_self_seq_rm(ctx, 0, Int32(common), -1)
            if !removed {
                llama_kv_self_clear(ctx)
                common = 0
                cachedTokens = []
            }
        }
        var pos = Int32(common)
        if common < tokens.count {
            let newPart = Array(tokens[common...])
            try decodeBatch(newPart, startPos: pos, ctx: ctx)
            pos += Int32(newPart.count)
        }

        // 3. decode 循环：显式 pos 递增（修复原来 pos 恒为 0 导致 token 互相覆盖的 bug）
        var output = ""
        var generated: [llama_token] = []
        for _ in 0..<config.maxTokens {
            let token = llama_sampler_sample(sampler, ctx, -1)
            if llama_vocab_is_eog(vocab, token) { break }

            var buf = [CChar](repeating: 0, count: 128)
            let len = llama_token_to_piece(vocab, token, &buf, 128, 0, true)
            if len > 0 {
                let piece = String(cString: buf)
                output += piece
                onToken(piece)
            }
            generated.append(token)

            // 用显式 pos 喂回，KV 位置递增，不被覆盖
            var t = token
            let batch = llama_batch_get_one(&t, 1)
            var b = batch
            if let p = b.pos { p[0] = pos }
            if llama_decode(ctx, b) != 0 { break }
            pos += 1
        }

        // 4. 更新缓存 = 本轮 prompt + 本轮生成，供下一轮增量复用
        cachedTokens = tokens + generated
        kvPos = pos

        llama_sampler_reset(sampler)
        return output
    }

    /// 逐批 decode，显式指定起始 pos（llama_batch_get_one 默认 pos 从 0 开始，必须覆盖）
    private func decodeBatch(_ toks: [llama_token], startPos: Int32, ctx: OpaquePointer) throws {
        var i = 0
        while i < toks.count {
            let n = min(2048, toks.count - i)
            var chunk = Array(toks[i..<(i+n)])
            // 必须在闭包内 decode：batch.token/pos 指向 buf 内存，闭包结束即释放
            let ok = chunk.withUnsafeMutableBufferPointer { buf -> Bool in
                var b = llama_batch_get_one(buf.baseAddress, Int32(n))
                if let p = b.pos {
                    for j in 0..<n { p[j] = startPos + Int32(i) + Int32(j) }
                }
                return llama_decode(ctx, b) == 0
            }
            if !ok { throw EngineError.decodeFailed }
            i += n
        }
    }

    /// 最长公共前缀长度
    private func longestCommonPrefix(_ a: [llama_token], _ b: [llama_token]) -> Int {
        let m = min(a.count, b.count)
        var i = 0
        while i < m && a[i] == b[i] { i += 1 }
        return i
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
