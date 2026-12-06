import SwiftUI
import WebKit

// 通用 wasm 运行时浏览器：加载 JSLinux / v86 / wasm-clang 等浏览器内核/编译器。
// 这些是纯 WebAssembly 实现，不需要越狱；iOS WKWebView 能否跑起来取决于引擎本身与设备性能。
struct WasmBrowserView: View {
    @Environment(\.dismiss) var dismiss
    @State private var url = "https://copy.sh/v86/?profile=linux26"
    @State private var goURL = "https://copy.sh/v86/?profile=linux26"

    // 已知的浏览器内核 / C 编译器 wasm 运行入口（用户可自行替换任意 URL）
    private let presets: [(String, String)] = [
        ("Linux x86 (v86)", "https://copy.sh/v86/?profile=linux26"),
        ("Linux (JSLinux)", "https://bellard.org/jslinux/"),
        ("C/C++ 编译 (Wandbox)", "https://wandbox.org/"),
        ("C++ 在线 (Compiler Explorer)", "https://godbolt.org/")
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presets.indices, id: \.self) { i in
                            Button(presets[i].0) { url = presets[i].1; goURL = presets[i].1 }.font(.caption)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(Capsule().stroke(.white.opacity(0.15)))
                        }
                    }.padding(.horizontal).padding(.vertical, 6)
                }
                HStack(spacing: 8) {
                    TextField("输入 wasm 运行时网址", text: $url)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .textFieldStyle(.roundedBorder)
                    Button("加载") { goURL = url }.buttonStyle(.borderedProminent)
                }.padding(.horizontal).padding(.bottom, 6)
                WasmWebView(urlString: goURL)
            }
            .navigationTitle("WASM 运行时")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
    }
}

struct WasmWebView: UIViewRepresentable {
    let urlString: String
    func makeUIView(context: Context) -> WKWebView {
        let wv = WKWebView()
        if let u = URL(string: urlString) { wv.load(URLRequest(url: u)) }
        return wv
    }
    func updateUIView(_ wv: WKWebView, context: Context) {
        if let u = URL(string: urlString), wv.url != u { wv.load(URLRequest(url: u)) }
    }
}
