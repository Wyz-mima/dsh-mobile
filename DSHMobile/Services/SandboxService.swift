import Foundation
import JavaScriptCore

// iOS 原生沙盒：JavaScriptCore 引擎执行 JS（合规、可跑插件）
// 通过 JSExport 注入原生 HTTP 桥，让沙盒内 JS 具备真实联网能力。
// iOS 不允许执行任意 shell/Python；JS 是苹果官方支持的脚本执行方式。
// 需要更强 Python 时可接 WKWebView + Pyodide（见 README）。

// MARK: - 原生联网桥（注入到 JS 全局）
@objc protocol HTTPBridgeExport: JSExport {
    func fetch(_ urlString: String) -> String
}

class HTTPBridge: NSObject, HTTPBridgeExport {
    func fetch(_ urlString: String) -> String {
        guard let url = URL(string: urlString) else { return "{\"error\":\"invalid url\"}" }
        let sem = DispatchSemaphore(value: 0)
        var out = ""
        URLSession.shared.dataTask(with: url) { data, _, err in
            if let d = data, let s = String(data: d, encoding: .utf8) {
                out = s
            } else {
                out = "{\"error\":\"\(err?.localizedDescription ?? "unknown")\"}"
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 10)
        return out
    }
}

struct SandboxService {
    static let `default` = SandboxService()

    struct RunResult {
        var ok: Bool
        var logs: [String]
        var value: Any?
        var error: String?
    }

    func run(code: String, input: Any?, timeout: TimeInterval = 5) async -> RunResult {
        await withCheckedContinuation { cont in
            let queue = DispatchQueue(label: "dsh.sandbox", qos: .userInitiated)
            queue.async {
                guard let ctx = JSContext() else {
                    cont.resume(returning: RunResult(ok: false, logs: [], error: "JSContext 创建失败")); return
                }
                var logs: [String] = []

                // 注入 console.log
                let console = JSValue(newObjectIn: ctx)!
                let logFn: @convention(block) (JSValue) -> Void = { v in logs.append(v.toString() ?? "") }
                console.setObject(logFn, forKeyedSubscript: NSString(string: "log"))
                ctx.setObject(console, forKeyedSubscript: NSString(string: "console"))

                // 注入原生联网桥：JS 里用 fetch(url) 同步拿到字符串
                ctx.setObject(HTTPBridge(), forKeyedSubscript: NSString(string: "__http"))
                ctx.evaluateScript("""
                var fetch = function(u){
                  try { var s = __http.fetch(u); try { return JSON.parse(s); } catch(e) { return s; } }
                  catch(e) { return { error: String(e) }; }
                };
                """)

                // 异常捕获
                var runtimeError: String?
                ctx.exceptionHandler = { _, ex in runtimeError = ex?.toString() }

                // 注入 input
                if let input = input {
                    let json = (try? JSONSerialization.data(withJSONObject: input)) ?? Data("{}".utf8)
                    let s = String(data: json, encoding: .utf8) ?? "{}"
                    ctx.setObject(s, forKeyedSubscript: NSString(string: "__input_json"))
                    ctx.evaluateScript("var input = JSON.parse(__input_json);")
                } else {
                    ctx.evaluateScript("var input = {};")
                }

                // 执行用户代码（包成函数以支持 return）；超时由外层 timeout 提示
                let wrapped = "(function(){\n\(code)\n})()"
                let value = ctx.evaluateScript(wrapped)

                let result = RunResult(
                    ok: runtimeError == nil,
                    logs: logs,
                    value: value?.toObject(),
                    error: runtimeError
                )
                cont.resume(returning: result)
            }
        }
    }
}
