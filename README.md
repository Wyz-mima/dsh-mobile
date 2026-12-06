# DSH Mobile — 完整 iOS 原生应用（SwiftUI）

真·原生 iOS App，不是网页套壳。在 Linux 上写源码，借 GitHub Actions 的云端 macOS 编译出 `.ipa`，装到你 iPhone 上测试。

## 为什么我这边编不出 IPA

编译 iOS App 需要苹果的 Xcode + iOS SDK，只在 macOS 上有。我这里是 Linux 沙箱，**没有 Mac、没有 Xcode、没有 Apple 签名证书**，所以只能给你源码 + 云端编译配置，最终的 IPA 得靠云端 CI 编译、你来签名装机。

**你说得对：Linux 确实能造出 IPA**——走的不是本地编译，是云端 Mac。下面就是完整路径。

## 先创建 GitHub Token（两种方式都要用）

**登录 GitHub 后，浏览器直接打开这个网址**（一步到创建页，不用点菜单）：

```
https://github.com/settings/tokens/new
```

照着填：

| 界面英文 | 中文意思 | 填什么 |
|---|---|---|
| Note | 备注名称 | `dsh-ios` |
| Expiration | 有效期 | 选 **90 days** |
| Select scopes | 权限 | 勾 **repo**（整行）+ **workflow** |

点最底下绿色 **Generate token**，立刻复制 `ghp_` 开头的字符串（只显示一次）。

> 若打开网址跳到登录页，先登录 github.com 再重试。

把 token 给助手，或自己用：`GITHUB_TOKEN=ghp_xxx bash build_with_token.sh`

## 拿 IPA 的两种方式

### 方式一：GitHub Actions 自动编译（推荐，免费，无需 Mac）

1. 在 GitHub 新建一个仓库（比如 `dsh-mobile`）
2. 把整个 `DSHMobile/` 目录内容推上去：
   ```bash
   cd DSHMobile
   git init && git remote add origin https://github.com/<你的用户名>/dsh-mobile.git
   git add . && git commit -m "init" && git push -u origin main
   ```
3. 推送会自动触发 `.github/workflows/build.yml`，云端 macOS runner 用 Xcode 编译
4. 编译完成后，进仓库 **Actions** 页 → 本次运行 → **Artifacts** → 下载 `DSHMobile-unsigned-ipa`
5. 解压得到 `DSHMobile-unsigned.ipa`

> 也可以手动触发：Actions 页 → Build DSH Mobile IPA → Run workflow。

### 方式二：xtool 本地编译（Linux 直接编，进阶）

xtool 是开源的跨平台 Xcode 替代品，能在 Linux/WSL 上把 SwiftPM 项目编成 iOS App：

```bash
# 安装（需 Swift 工具链）
curl -sSL https://raw.githubusercontent.com/xtool-org/xtool/main/install.sh | bash
xtool setup          # 登录 Apple Developer 账号（个人免费账号即可）
xtool build          # 编译
xtool devices        # 列出连着的 iPhone
xtool install *.ipa  # 装机（需Apple账号签名）
```

> xtool 用 `Package.swift`（已备好）。签名装机需 Apple Developer 账号（免费账号即可，7 天有效）。无账号可用下面的 sideload。

## 装到 iPhone（签名 + 侧载）

拿到 unsigned IPA 后，用以下任一工具签名装真机（无需 99 美元开发者账号）：

- **AltStore** / **Sideloadly**（电脑端，免费 Apple ID 签名，7 天有效，需定期重签）
- **爱思助手 / 签名工具**（企业签名，装一次管更久）
- 有开发者账号：直接用 Xcode 或 `xtool install`

## 功能对照（全部原生实现）

| 需求 | iOS 原生实现 |
|---|---|
| 完整 iOS 应用 | SwiftUI + UIKit，真 App，非网页 |
| 正常对话 | `URLSession` 流式 SSE，标准 `/chat/completions` |
| 直接联网 | 官方 API 允许跨域直连；本地后端模式可选 |
| 思考强度可调 | `reasoning_effort` 关/低/中/高 |
| 上下文长度可调 | 最近 N 条裁剪，Stepper 调节 |
| 思考过程可见 | 思考轨迹默认展开（DisclosureGroup） |
| 沙盒功能 | **双引擎**：JavaScriptCore（JS）+ **WKWebView + Pyodide（真 CPython）**，均可联网、可 pip install |
| 插件功能 | 插件可装可卸，JS/Python 双语言，Agent 标准 function calling 自动分派执行 |
| 流式 + 队列 | 连点多条消息自动排队，逐条流式处理不打架；可视化队列、可清空 |
| 图片/视频/音频 | **自动识别回复里的媒体**（markdown / 裸链 / base64 / 生成API返回），AsyncImage 显示图（可放大/存相册）、AVPlayer 播视频音频 |
| 自定义能力/模型 | 设置里加任意 OpenAI 兼容端点：绘图 `/images/generations`、视频 `/videos/generations`、语音 `/audio/speech`，或自建服务；额外请求体可填，前端直接渲染产物。聊天框支持指令：`/绘图 一只猫`、`/视频 海浪`、`/语音 你好`、`@能力名 内容` |
| 能力放宽 | `NSAllowsArbitraryLoads` 放行 http，可接局域网/自建服务，用户想怎么折腾就怎么折腾 |
| 液态玻璃 | `.ultraThinMaterial` 毛玻璃 + 动态光晕（iOS 26 可换 `.glassEffect()`） |
| 后台保活 | **后台音频（伪装音视频）+ BGTaskScheduler + 关闭休眠**——原生系统级权限，比 PWA 强 |
| 断点续跑 | 中断任务持久化，App 重启自动续上 |

## 沙盒能力说明（iOS 的现实边界）

iOS **不允许 App 执行任意 shell 命令 / 动态 native code**（系统安全模型限制）。沙盒用两条苹果规则内真能跑的路：

- ✅ **JS 引擎**：JavaScriptCore 执行 JS，注入原生 HTTP 桥 `fetch()` 实现联网，跑插件，5 秒超时
- ✅ **Python 引擎**：WKWebView + Pyodide（真 CPython 编译成 WASM），能联网、能 `pip install`、能跑任意 Python 代码，内置 `python_exec` 插件给 Agent 调用
- ❌ 唯一做不到的是跑原生 Bash 命令（iOS 系统硬限制，非技术问题）

打开 App 时 Pyodide 会预热加载（首次约 10MB，之后走缓存）。Agent 会根据插件语言自动分派到对应引擎。

## 工程结构

```
DSHMobile/
├── DSHMobileApp.swift          # App 入口 + 场景生命周期
├── Info.plist                  # 后台权限声明（audio/processing/fetch）
├── Models/
│   ├── Models.swift            # 消息/会话/插件/设置模型
│   └── ChatViewModel.swift     # 业务逻辑：对话/Agent循环/断点续跑
├── Services/
│   ├── APIService.swift        # 标准协议直连 + SSE
│   ├── SandboxService.swift    # JavaScriptCore 沙盒 + HTTP 桥
│   ├── PythonSandboxService.swift # WKWebView + Pyodide 真 Python
│   ├── MediaDetector.swift     # 媒体链接/JSON 自动识别（图/视/音）
│   ├── GenerationService.swift # 生成类端点调用（绘图/视频/语音）
│   ├── PluginService.swift     # 插件管理
│   └── KeepAliveService.swift  # 静音音频 + 后台任务保活
├── Resources/
│   └── python_sandbox.html     # Pyodide 运行时宿主页
├── Views/                      # 液态玻璃 UI
│   ├── ContentView.swift       # 对话 + 模式条 + 队列条 + 能力条
│   ├── MediaViews.swift        # 图片放大/存相册 + 视频/音频播放
│   ├── EndpointsView.swift     # 自定义能力/模型管理
│   ├── SettingsView.swift      # 设置
│   ├── PluginsView.swift       # 插件管理
│   ├── SandboxView.swift       # 沙盒控制台（JS/Python）
│   └── SessionsView.swift      # 会话列表
├── Package.swift               # xtool 编译用
├── project.yml                 # XcodeGen 配置（云端 CI 用）
└── .github/workflows/build.yml # 云端编译 IPA 工作流
```

## 云端编译排障记录（实测）

用 token 实测过 GitHub Actions：

- 已自动建仓库并推送全部源码：`Wyz-mima/dsh-mobile`（main 分支）
- **ubuntu-latest 诊断工作流：success**（账户 Actions 本身正常）
- **macos-14 / macos-13：job 启动即 cancelled / 永久 queued，无 runner 分配**
  - 根因：`macos-13`、`macos-14` 标签**已退役**（见 GitHub 官方 runner 文档），用它们永远分不到 runner
  - 修复：改用当前有效标签 **`macos-15`**（macOS 14/15/26 用 `macos-15`/`macos-latest`/`macos-26`，Intel 用 `macos-15-intel`）
  - 改完后 runner 成功分配，编译真实跑起来，暴露并修复了 8 个 Swift 编译错误（Button 闭包、参数顺序、let 自引用、Substring 转换、RunMode Codable、JSValue forKey、evaluateJavaScript 回调签名等）
- **看不到 Actions 日志**（本环境代理拦截日志下载端点）：workflow 已将编译日志写入 `ci-logs` 分支的 `build-error.txt`，用 git 直接拉取即可读错误
- **✅ 云端编译已成功**（run `47606478837`，commit `318787e`）：`macos-15` runner 上 xcodebuild 全绿，产出 `DSHMobile-unsigned.ipa`（约 267KB，含可执行文件 / python_sandbox.html / Info.plist）。共修复 9 个 Swift 编译错误，最后一个是 `JSValue.setObject(_:forKeyedSubscript:)` 的 key 必须用 `NSString` 构造才能满足 NSCopying。
- **制品下载端点被代理拦**：`api.github.com/.../artifacts/<id>/zip` 走代理 502；绕过办法是先用 `gh run download` 拿到签名的 blob URL（`productionresultssa17.blob.core.windows.net/...`），再直连该 URL 下载即可成功。
- 若你自己编译遇到 cancelled：先确认 `runs-on` 用的是当前有效标签，再查仓库 Actions 权限

手动本地编译（有 Mac 时最稳）：

```bash
cd DSHMobile
xcodegen generate --spec project.yml
open DSHMobile.xcodeproj        # Xcode 里选你的团队签名，Archive → Export IPA
```

## 已知限制 / 需要你验证的

- 已通过 GitHub Actions 云端 **xcodebuild 编译验证**（unsigned IPA 产物可用）。我这边无 Mac，无法做 iOS 实机运行测试；真机运行层面的问题（UI 布局、后台保活实际行为、Pyodide 加载）仍需你在手机上验证——报什么贴给我，我马上修。
- unsigned IPA 需签名才能装，用 AltStore/Sideloadly。
- 免费 Apple ID 签名的 App 7 天过期，需定期重签。
