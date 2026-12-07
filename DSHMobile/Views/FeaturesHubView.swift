import SwiftUI

// MARK: - 新功能聚合中心
// 把本轮新增的独立功能集中到一个入口，避免分散改动主界面。
struct FeaturesHubView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var vm: ChatViewModel
    @State private var showQuickPhrases = false
    @State private var showPersonas = false
    @State private var showProfile = false
    @State private var showSnippets = false
    @State private var showUsageCharts = false
    @State private var showCodePlayground = false
    @State private var showSessionInsights = false
    @State private var showPrivacy = false
    @State private var showThemeEditor = false
    @State private var showMotion = false
    @State private var showAgentPlan = false
    @State private var showCodeWorkspace = false
    @State private var showKnowledgeBoost = false
    @State private var showNativeTools = false
    @State private var showImageEdit = false
    @State private var showMediaAsync = false
    @State private var showRules = false
    @State private var showMCP = false
    @State private var showEcosystem = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("本轮新增能力，全部本地存储、可随时修改。")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("个性化") {
                    hubRow(icon: "text.bubble", color: .teal, title: "快捷短语栏",
                           desc: "常用提示词一键填入输入框，可自定义") {
                        showQuickPhrases = true
                    }
                    hubRow(icon: "person.crop.circle.badge.checkmark", color: .indigo, title: "角色提示词库",
                           desc: "内置代码/写作/翻译/老师角色，一键切换") {
                        showPersonas = true
                    }
                    hubRow(icon: "person.text.rectangle", color: .orange, title: "用户画像",
                           desc: "记住称呼/职业/偏好，自动注入每次对话") {
                        showProfile = true
                    }
                }

                Section("编程助手") {
                    hubRow(icon: "code", color: .blue, title: "代码片段库",
                           desc: "收藏常用代码，搜索与快速插入") {
                        showSnippets = true
                    }
                    hubRow(icon: "terminal", color: .purple, title: "代码游乐场",
                           desc: "编辑并运行 JS/Python 代码，语法高亮预览") {
                        showCodePlayground = true
                    }
                }

                Section("数据统计") {
                    hubRow(icon: "chart.line.uptrend.xyaxis", color: .green, title: "用量图表",
                           desc: "Token 消耗/费用趋势、按模型分布（Swift Charts）") {
                        showUsageCharts = true
                    }
                    hubRow(icon: "chart.bar.xaxis", color: .pink, title: "会话分析",
                           desc: "会话概览、活跃度热力图、高频词 Top 10") {
                        showSessionInsights = true
                    }
                }

                Section("外观与隐私") {
                    hubRow(icon: "paintbrush", color: .cyan, title: "自定义主题",
                           desc: "自选渐变与强调色，导入导出主题 JSON") {
                        showThemeEditor = true
                    }
                    hubRow(icon: "hand.raised.fingers.spread", color: .red, title: "隐私中心",
                           desc: "无痕会话、发送脱敏、加密备份、闲置锁屏") {
                        showPrivacy = true
                    }
                    hubRow(icon: "sparkles", color: .purple, title: "交互动效",
                           desc: "弹簧拖拽、视差头图、共享元素转场、触觉反馈") {
                        showMotion = true
                    }
                }

                Section("智能体与知识") {
                    hubRow(icon: "list.bullet.clipboard", color: .teal, title: "Agent 计划模式",
                           desc: "目标分解、步骤时间线、失败自我反思重试") {
                        showAgentPlan = true
                    }
                    hubRow(icon: "books.vertical", color: .brown, title: "知识检索增强",
                           desc: "BM25+向量混合检索、引用溯源、元数据管理") {
                        showKnowledgeBoost = true
                    }
                    hubRow(icon: "folder.badge.gearshape", color: .gray, title: "代码工作区",
                           desc: "导入代码树、语法高亮、统计与审查清单") {
                        showCodeWorkspace = true
                    }
                    hubRow(icon: "plug.and.cable", color: .mint, title: "MCP 工具服务器",
                           desc: "连接 MCP 服务、发现工具、测试调用") {
                        showMCP = true
                    }
                    hubRow(icon: "gearshape.2", color: .indigo, title: "自动化规则",
                           desc: "关键词/时间触发，自动切换角色与前缀") {
                        showRules = true
                    }
                }

                Section("系统能力") {
                    hubRow(icon: "hammer.fill", color: .orange, title: "AI 原生工具",
                           desc: "日历/提醒/剪贴板/通知/通讯录/语音播报") {
                        showNativeTools = true
                    }
                    hubRow(icon: "photo.on.rectangle.angled", color: .pink, title: "图片编辑器",
                           desc: "裁剪、调色、8 款滤镜、前后对比、导出") {
                        showImageEdit = true
                    }
                    hubRow(icon: "waveform.and.mic", color: .red, title: "语音转写",
                           desc: "实时语音识别、时间戳分段、导出文本") {
                        showMediaAsync = true
                    }
                    hubRow(icon: "app.badge.checkmark", color: .blue, title: "苹果生态",
                           desc: "聚焦搜索索引、会话导出分享、深链唤起") {
                        showEcosystem = true
                    }
                }
            }
            .navigationTitle("新功能")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showQuickPhrases) { QuickPhraseManagerView() }
            .sheet(isPresented: $showPersonas) { PersonaLibraryView() }
            .sheet(isPresented: $showProfile) { UserProfileView() }
            .sheet(isPresented: $showSnippets) {
                CodeSnippetLibraryView { _ in
                    // 片段库在此中心仅作浏览/编辑；填入输入框的快捷路径在主界面快捷栏提供。
                }
            }
            .sheet(isPresented: $showCodePlayground) { CodePlaygroundView() }
            .sheet(isPresented: $showUsageCharts) { UsageChartsView() }
            .sheet(isPresented: $showSessionInsights) {
                SessionInsightsView(sessions: vm.sessions)
            }
            .sheet(isPresented: $showPrivacy) { PrivacyDashboardView() }
            .sheet(isPresented: $showThemeEditor) { CustomThemeEditorView() }
            .sheet(isPresented: $showMotion) { MotionShowcaseView() }
            .sheet(isPresented: $showAgentPlan) { AgentPlanView() }
            .sheet(isPresented: $showCodeWorkspace) { CodeWorkspaceView() }
            .sheet(isPresented: $showKnowledgeBoost) { KnowledgeEnhancementView() }
            .sheet(isPresented: $showNativeTools) { NativeToolsView() }
            .sheet(isPresented: $showImageEdit) { ImageEditView() }
            .sheet(isPresented: $showMediaAsync) { TranscriptionView() }
            .sheet(isPresented: $showRules) { RulesView() }
            .sheet(isPresented: $showMCP) { MCPServersView() }
            .sheet(isPresented: $showEcosystem) { AppleEcosystemHubView() }
        }
    }

    @ViewBuilder
    private func hubRow(icon: String, color: Color, title: String, desc: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3).foregroundStyle(color)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(desc).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
