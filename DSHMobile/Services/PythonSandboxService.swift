import Foundation
import WebKit
import SwiftUI

// 真 Python 沙盒：WKWebView + Pyodide（CPython 编译为 WebAssembly）
// 这是 iOS 沙盒规则内唯一能跑真 Python 的方案（纯 JS 引擎跑不了 CPython）。
@MainActor
final class PythonSandboxService: NSObject, ObservableObject {
    static let shared = PythonSandboxService()

    @Published var isReady = false
    @Published var statusText = "未初始化"
    @Published var logs: [String] = []

    private var webView: WKWebView!
    private var pending: [String: CheckedContinuation<RunResult, Never>] = [:]
    private var readyWaiters: [CheckedContinuation<Void, Never>] = []
    private var counter = 0

    struct RunResult {
        var ok: Bool
        var logs: [String]
        var value: Any?
        var error: String?
    }

    override init() {
        super.init()
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptEnabled = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let content = WKUserContentController()
        content.add(self, name: "pyResult")
        content.add(self, name: "pyStatus")
        config.userContentController = content

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self

        // 用 baseURL 指向 CDN，避免本地加载的跨域问题；内嵌 HTML 保证任何构建方式都能用
        var html = pythonFallbackHTML
        if let url = Bundle.main.url(forResource: "python_sandbox", withExtension: "html"),
           let disk = try? String(contentsOf: url) {
            html = disk
        }
        webView.loadHTMLString(html, baseURL: URL(string: "https://cdn.jsdelivr.net/pyodide/v0.26.2/full/")!)

        // 超时兜底：90s 还没就绪（CDN 慢/断了）就唤醒等待者，返回明确错误而不是永久卡住
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 90_000_000_000)
            guard let self, !self.isReady else { return }
            let waiters = self.readyWaiters; self.readyWaiters.removeAll()
            for c in waiters { c.resume() }
        }
    }

    func run(code: String, input: Any?, timeout: TimeInterval = 30) async -> RunResult {
        // 事件驱动等待就绪：ready 时立刻唤醒，不再 300ms 轮询空转
        if !isReady {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                readyWaiters.append(cont)
            }
        }
        guard isReady else {
            return RunResult(ok: false, logs: [], error: "Python 运行时未就绪：\(statusText)")
        }
        let id = "req_\(counter)"; counter += 1
        let safeInput: Any = input ?? [String: Any]()
        let inputJSON = (try? JSONSerialization.data(withJSONObject: safeInput)) ?? Data("{}".utf8)
        let inputStr = String(data: inputJSON, encoding: .utf8) ?? "{}"

        return await withCheckedContinuation { cont in
            pending[id] = cont
            let escaped = code.replacingOccurrences(of: "\\", with: "\\\\")
                              .replacingOccurrences(of: "`", with: "\\`")
                              .replacingOccurrences(of: "${", with: "\\${")
            let js = "runPython(`\(escaped)`, JSON.parse(`\(inputStr)`), `\(id)`);"
            webView.evaluateJavaScript(js, completionHandler: nil)

            // 超时兜底
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if let c = pending.removeValue(forKey: id) {
                    c.resume(returning: RunResult(ok: false, logs: [], error: "执行超时（>\(Int(timeout))s）"))
                }
            }
        }
    }

    func install(package: String) async -> RunResult {
        guard isReady else { return RunResult(ok: false, logs: [], error: "Python 未就绪") }
        let escaped = package.replacingOccurrences(of: "'", with: "\\'")
        return await withCheckedContinuation { cont in
            webView.evaluateJavaScript("installPkg('\(escaped)').then(r => window.webkit.messageHandlers.pyResult.postMessage({id:'__install__', ok:r.ok, result:r.result, error:r.error}));") { _, _ in
                cont.resume(returning: RunResult(ok: true, logs: [], value: "已提交安装请求"))
            }
        }
    }
}

// MARK: - WKScriptMessageHandler
extension PythonSandboxService: WKScriptMessageHandler {
    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body
        Task { @MainActor in
            guard let d = body as? [String: Any] else { return }
            if message.name == "pyStatus" {
                let status = d["status"] as? String ?? ""
                let detail = d["detail"] as? String ?? ""
                statusText = detail
                let wasReady = isReady
                isReady = (status == "ready")
                if isReady && !wasReady {
                    let waiters = readyWaiters; readyWaiters.removeAll()
                    for c in waiters { c.resume() }
                }
                if status == "error" {
                    let waiters = readyWaiters; readyWaiters.removeAll()
                    for c in waiters { c.resume() }
                }
                if !detail.isEmpty { logs.append(detail) }
            } else if message.name == "pyResult" {
                let id = d["id"] as? String ?? ""
                let r = RunResult(
                    ok: d["ok"] as? Bool ?? false,
                    logs: d["logs"] as? [String] ?? [],
                    value: d["result"],
                    error: d["error"] as? String
                )
                if id == "__install__" {
                    // 安装请求：只记录日志
                    logs.append(r.ok ? "✅ \(String(describing: r.value ?? ""))" : "❌ \(r.error ?? "")")
                } else if let c = pending.removeValue(forKey: id) {
                    c.resume(returning: r)
                }
            }
        }
    }
}

extension PythonSandboxService: WKNavigationDelegate {
    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in statusText = "加载失败：\(error.localizedDescription)" }
    }
}

// 兜底 HTML（bundle 资源缺失时用）
private let pythonFallbackHTML = """
<!DOCTYPE html><html><head>
<script src="https://cdn.jsdelivr.net/pyodide/v0.26.2/full/pyodide.js"></script>
</head><body><script>
let pyodide=null,ready=false;
function post(n,p){try{window.webkit.messageHandlers[n].postMessage(p)}catch(e){}}
async function init(){try{post('pyStatus',{status:'loading',detail:'加载 Python…'});pyodide=await loadPyodide();ready=true;post('pyStatus',{status:'ready',detail:'Python '+pyodide.version+' 就绪'})}catch(e){post('pyStatus',{status:'error',detail:String(e)})}}
async function runPython(code,input,id){if(!ready){post('pyResult',{id:id,ok:false,error:'未就绪',logs:[]});return}
try{pyodide.globals.set('__c',code);pyodide.globals.set('__i',input);const out=pyodide.runPython('import sys,io,json\\n_b=io.StringIO()\\n_o=sys.stdout\\nsys.stdout=_b\\ntry:\\n _inp=__i.to_py() if hasattr(__i,"to_py") else __i\\n _ns={"input":_inp,"__builtins__":__builtins__}\\n exec(compile(__c,"<dsh>","exec"),_ns)\\n _v=_ns.get("result",None)\\nfinally:\\n sys.stdout=_o\\n json.dumps({"stdout":_buf.getvalue() if False else _b.getvalue(),"result":_v},default=str)');const p=JSON.parse(out||'{}');post('pyResult',{id:id,ok:true,logs:String(p.stdout||'').split('\\n').filter(Boolean),result:p.result||null})}catch(e){post('pyResult',{id:id,ok:false,logs:[],error:String(e)})}}
init();
</script></body></html>
"""
