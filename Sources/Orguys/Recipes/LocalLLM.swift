import Foundation
import llama
import OrguysCore

/// A small language model running fully on this Mac through llama.cpp (Metal).
/// The model file lies in ~/Library/Application Support/Orgize/Models; orguys never downloads anything.
/// One generation at a time; the model stays loaded after first use and is freed after 2 idle minutes,
/// or at once when the Mac runs short of memory.
actor LocalLLM {
    static let shared = LocalLLM()

    static let modelFileName = "Qwen_Qwen3.5-4B-Q4_K_M.gguf"

    static var modelURL: URL {
        DataFile.folder.appendingPathComponent("Models", isDirectory: true)
            .appendingPathComponent(modelFileName)
    }

    nonisolated static var isInstalled: Bool { FileManager.default.fileExists(atPath: modelURL.path) }

    private var model: OpaquePointer? { didSet { Self.loaded = model } }
    /// Mirror for the exit handler: llama.cpp's Metal backend asserts at process exit if a model is still loaded.
    nonisolated(unsafe) private static var loaded: OpaquePointer?
    nonisolated(unsafe) private static var exitHandlerSet = false
    private var unloadTask: Task<Void, Never>?

    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global(qos: .utility))

    private init() {
        llama_backend_init()
        pressure.setEventHandler { Task { await LocalLLM.shared.unload() } }
        pressure.activate()
    }

    private func load() -> OpaquePointer? {
        if let model { return model }
        guard Self.isInstalled else { return nil }
        var p = llama_model_default_params()
        p.n_gpu_layers = 99
        model = llama_model_load_from_file(Self.modelURL.path, p)
        if model != nil, !Self.exitHandlerSet {
            // Registered after the backend's own teardown, so it runs first: free the model, then the backend.
            Self.exitHandlerSet = true
            atexit {
                if let m = LocalLLM.loaded { llama_model_free(m); LocalLLM.loaded = nil }
                llama_backend_free()
            }
        }
        return model
    }

    private func scheduleUnload() {
        unloadTask?.cancel()
        unloadTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(120), tolerance: .seconds(10))
            guard !Task.isCancelled else { return }
            await self?.unload()
        }
    }

    private func unload() {
        if let model { llama_model_free(model) }
        model = nil
    }

    private static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: #"<\|[^|>]{0,40}\|>|</?think>"#, with: " ", options: .regularExpression)
    }

    /// Chat-style generation. `system` and `user` are plain text; thinking mode is switched off.
    func generate(system: String, user: String, maxTokens: Int = 320, temperature: Float = 0.4, think: Bool = false) -> String? {
        guard let model = load() else { return nil }
        defer { scheduleUnload() }
        let vocab = llama_model_get_vocab(model)

        // Qwen chat format; the empty think block skips the reasoning phase.
        // Text from a web page must not be able to close its turn and speak as the system.
        let system = Self.plain(system), user = Self.plain(user)
        let prompt = "<|im_start|>system\n\(system)<|im_end|>\n<|im_start|>user\n\(user)<|im_end|>\n<|im_start|>assistant\n"
            + (think ? "<think>\n" : "<think>\n\n</think>\n\n")
        var tokens = [llama_token](repeating: 0, count: prompt.utf8.count + 16)
        let n = llama_tokenize(vocab, prompt, Int32(prompt.utf8.count), &tokens, Int32(tokens.count), true, true)
        guard n > 0 else { return nil }
        tokens = Array(tokens.prefix(Int(n)))

        var cp = llama_context_default_params()
        cp.n_ctx = UInt32(max(2048, tokens.count + maxTokens + 64))
        cp.n_batch = UInt32(max(512, tokens.count))
        guard let ctx = llama_init_from_model(model, cp) else { return nil }
        defer { llama_free(ctx) }

        let chain = llama_sampler_chain_init(llama_sampler_chain_default_params())
        defer { llama_sampler_free(chain) }
        llama_sampler_chain_add(chain, llama_sampler_init_top_k(40))
        llama_sampler_chain_add(chain, llama_sampler_init_top_p(0.9, 1))
        llama_sampler_chain_add(chain, llama_sampler_init_temp(temperature))
        llama_sampler_chain_add(chain, llama_sampler_init_dist(UInt32.random(in: 0...UInt32.max)))

        var out = [CChar]()
        var batch = tokens.withUnsafeMutableBufferPointer { llama_batch_get_one($0.baseAddress, Int32($0.count)) }
        guard llama_decode(ctx, batch) == 0 else { return nil }
        var next: llama_token = 0
        for _ in 0..<maxTokens {
            if Task.isCancelled { break }
            next = llama_sampler_sample(chain, ctx, -1)
            if llama_vocab_is_eog(vocab, next) { break }
            var buf = [CChar](repeating: 0, count: 256)
            let len = llama_token_to_piece(vocab, next, &buf, Int32(buf.count), 0, false)
            if len > 0 { out += buf.prefix(Int(len)) }
            batch = withUnsafeMutablePointer(to: &next) { llama_batch_get_one($0, 1) }
            guard llama_decode(ctx, batch) == 0 else { break }
        }
        let text = String(decoding: out.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let answer = think ? (text.components(separatedBy: "</think>").dropFirst().last ?? "") : text
        return answer.replacingOccurrences(of: #"(?s)<think>.*?</think>"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
