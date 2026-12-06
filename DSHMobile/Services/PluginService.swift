import Foundation

// 插件管理：本地持久化 + 内置默认插件
final class PluginStore: ObservableObject {
    @Published var plugins: [Plugin] = []
    private let key = "dsh_plugins"

    init() { load() }

    func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let arr = try? JSONDecoder().decode([Plugin].self, from: data), !arr.isEmpty else {
            plugins = Self.defaults
            save()
            return
        }
        plugins = arr
    }
    func save() {
        if let data = try? JSONEncoder().encode(plugins) { UserDefaults.standard.set(data, forKey: key) }
    }
    func add(_ p: Plugin) { plugins.removeAll { $0.name == p.name }; plugins.append(p); save() }
    func remove(_ p: Plugin) { plugins.removeAll { $0.id == p.id }; save() }

    static let defaults: [Plugin] = [
        Plugin(name: "python_exec", desc: "【Python】执行任意 Python 代码，参数 code（可联网、可 pip install）",
               code: """
import json
code = input.get('code', 'print("hello")')
g = {'input': input, '__builtins__': __builtins__}
exec(compile(code, '<dsh>', 'exec'), g)
result = g.get('result', None)
json.dumps({'ok': True, 'result': result}, default=str)
""",
               language: "python",
               parameters: ["type":"object","properties":["code":["type":"string","description":"要执行的 Python 代码，用 result 变量返回结果"]],"required":["code"]]),
        Plugin(name: "calculator", desc: "安全算术计算，参数 expr",
               code: """
               if (!/^[0-9+\\-*/().% ]+$/.test(String(input.expr||''))) throw new Error('非法表达式');
               return { ok: true, result: Function('return ('+input.expr+')')() };
               """,
               parameters: ["type":"object","properties":["expr":["type":"string"]],"required":["expr"]]),
        Plugin(name: "current_time", desc: "当前时间",
               code: "return { ok: true, result: new Date().toISOString() };",
               parameters: ["type":"object","properties":[:]]),
        Plugin(name: "text_stats", desc: "统计文本字数/行数",
               code: """
               var t = String(input.text||'');
               return { ok: true, result: { chars: t.length, lines: t.split('\\n').length } };
               """,
               parameters: ["type":"object","properties":["text":["type":"string"]],"required":["text"]]),
        // 配置工具：AI 可直接帮用户查看/修改 App 设置（在 ChatViewModel 里原生处理）
        Plugin(name: "app_config", desc: "读取或修改 App 设置。参数 action=get|set, key=设置项名, value=新值（JSON）。可改 baseURL/apiKey/model/reasoningEffort/systemPrompt/maxContext/useLocalModel 等。",
               code: "return { ok: true, result: 'handled by app' };",
               parameters: ["type":"object","properties":[
                   "action":["type":"string","enum":["get","set","list"]],
                   "key":["type":"string"],
                   "value":["description":"任意 JSON 值"]
               ],"required":["action"]])
    ]

    // 转成标准 function calling 的 tools 定义
    func toolDefinitions() -> [[String: Any]] {
        plugins.map { p in
            ["type": "function", "function": [
                "name": p.name,
                "description": p.desc,
                "parameters": p.parameters
            ]]
        }
    }
}
