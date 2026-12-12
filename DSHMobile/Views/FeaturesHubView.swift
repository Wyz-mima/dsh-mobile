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
    @State private var showFluidMotion = false
    @State private var showBudgetRing = false
    @State private var showDevToolbox = false
    @State private var showAudioScope = false
    @State private var showHabits = false
    @State private var showPipeline = false
    @State private var showLiveActivity = false
    @State private var showKnowledgeGraph = false
    @State private var showDataGovernance = false
    @State private var showEndpointHealth = false
    @State private var showWidgetStudio = false
    @State private var showCodeNavigator = false
    @State private var showCommandPalette = false
    @State private var showFocusTimer = false
    @State private var showPromptLab = false
    @State private var showSiriIntents = false
    @State private var showMultiAgent = false
    @State private var showLiveCaptions = false
    @State private var showTranslation = false
    @State private var showHealthInsights = false
    @State private var showLocation = false
    @State private var showCalendar = false
    @State private var showPassword = false
    @State private var showJournal = false
    @State private var showMath = false
    @State private var showSpeech = false
    @State private var showForge = false
    @State private var showRegex = false
    @State private var showWidgetLab = false
    @State private var showDeepLink = false
    @State private var showLedger = false
    @State private var showMindMap = false
    @State private var showScore = false
    @State private var showDecision = false
    @State private var showTypeLab = false
    @State private var showWatermark = false
    @State private var showMilestone = false
    @State private var showCurrency = false
    @State private var showPlanner = false
    @State private var showDice = false
    @State private var showGestureRecorder = false
    @State private var showProgressMotion = false
    @State private var showHabitHeatmap = false
    @State private var showOKR = false
    @State private var showHTTPDebugger = false
    @State private var showPromptChain = false
    @State private var showImageQA = false
    @State private var showRolePlay = false
    @State private var showOpenAPI = false
    @State private var showNotificationHub = false
    @State private var showSpringLab = false
    @State private var showWordCloud = false
    @State private var showFocusForest = false
    @State private var showPasswordAudit = false
    @State private var showUnitConverter = false
    @State private var showVideoCut = false
    @State private var showWhiteboard = false
    @State private var showAnnotation = false
    @State private var showColorHarmony = false
    @State private var showCalendarSub = false
    @State private var showHapticLab = false
    @State private var showDocSum = false
    @State private var showAlgorithmLab = false
    @State private var showBarcode = false
    @State private var showMoodPalette = false
    @State private var showGitGraph = false
    @State private var showPromptDuel = false
    @State private var showDocScan = false
    @State private var showPodcast = false
    @State private var showParallax = false
    @State private var showSudoku = false
    @State private var showFlashcard = false
    @State private var showNotes = false
    @State private var showWeekly = false
    @State private var showStopwatch = false
    @State private var showWorldClock = false
    @State private var showMorse = false
    @State private var showRadix = false
    @State private var showBreathing = false
    @State private var showReading = false
    @State private var showMagneticGrid = false
    @State private var showAISearchDesk = false
    @State private var showEmotionTone = false
    @State private var showHabitPact = false
    @State private var showAPIContractLab = false
    @State private var showShortcutFlow = false
    @State private var showDashBoardForge = false
    @State private var showDecisionMatrix = false
    @State private var showTemplateEngine = false
    @State private var showTripPlanner = false
    @State private var showVoiceNotes = false
    @State private var showPasswordForge = false
    @State private var showMarkdownStudio = false
    @State private var showMeditationTimer = false
    @State private var showUnitMaster = false
    @State private var showMemoryAlbum = false
    @State private var showJSONWorkbench = false
    @State private var showDailyInspire = false
    @State private var showFocusStats = false
    @State private var showRippleCanvas = false
    @State private var showFlipCardGallery = false
    @State private var showSchemaBuilder = false
    @State private var showToolCallDesigner = false
    @State private var showAchievementVault = false
    @State private var showMoodWeather = false
    @State private var showSwiftUISnippetGen = false
    @State private var showMergeConflictResolver = false
    @State private var showPDFStudio = false
    @State private var showAppIconStudio = false
    @State private var showBrewTimer = false
    @State private var showRecipeBox = false
    @State private var showArtQR = false
    @State private var showColorBlindLab = false
    @State private var showWorldBuilder = false
    @State private var showPoetryDeck = false
    @State private var showMazeLab = false
    @State private var showLunarCalendar = false
    @State private var showMetronome = false
    @State private var showPlaylistMaker = false
    @State private var showGlassMaterialLab = false
    @State private var showToolBazaarLab = false
    @State private var showMultimodalStudio = false
    @State private var showSleepRhythmLab = false
    @State private var showSQLDojo = false
    @State private var showShortcutFlowLab = false
    @State private var showParticleFieldLab = false
    @State private var showStreamRenderLab = false
    @State private var showLifeBalanceWheel = false
    @State private var showCodeHealthLab = false
    @State private var showGesturePatternLab = false
    @State private var showTokenCostLab = false
    @State private var showFactCheckLab = false
    @State private var showVoiceTuneLab = false
    @State private var showColorPersonaLab = false
    @State private var showCircadianLab = false
    @State private var showDocGenLab = false
    @State private var showChartStudioLab = false
    @State private var showFileOpsLab = false
    @State private var showWidgetLayoutLab = false
    @State private var showSuperAgent = false
    @State private var showLocalInference = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("本轮新增能力，全部本地存储、可随时修改。")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("🔥 DeepSeek Super-agent（新架构）") {
                    hubRow(icon: "network", color: .green, title: "超级智能体 Super-agent",
                           desc: "Router 常驻调度 + Worker 隔离并发 + 事件驱动 + Watchdog 自愈，跨会话持久") {
                        showSuperAgent = true
                    }
                    hubRow(icon: "cpu", color: .indigo, title: "端侧推理引擎",
                           desc: "Metal+NEON 加速，GPU卸载层数/量化/KV缓存/Flash Attention 可调（引擎待接入）") {
                        showLocalInference = true
                    }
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
                    hubRow(icon: "wrench.and.screwdriver", color: .teal, title: "开发者工具箱",
                           desc: "JSON 美化校验、正则高亮替换、Base64、时间戳互转") {
                        showDevToolbox = true
                    }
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
                    hubRow(icon: "chart.bar.doc.horizontal", color: .mint, title: "预算环形仪表",
                           desc: "同心多环展示今日/会话费用与请求强度，按模型堆叠") {
                        showBudgetRing = true
                    }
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
                    hubRow(icon: "hand.raised.fingers.spread", color: .orange, title: "数据治理中心",
                           desc: "数据血缘地图、定向删除、口令加密备份与恢复") {
                        showDataGovernance = true
                    }
                    hubRow(icon: "drop.rectangle", color: .cyan, title: "流体玻璃动效",
                           desc: "流体气泡、折叠卡片、物理开关、打字机粒子、侧滑抽屉") {
                        showFluidMotion = true
                    }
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
                    hubRow(icon: "link.badge.plus", color: .cyan, title: "工具流水线",
                           desc: "把多个已注册工具串成流水线，上一步输出注入下一步") {
                        showPipeline = true
                    }
                    hubRow(icon: "circle.and.line.horizontal", color: .indigo, title: "知识图谱",
                           desc: "从知识库抽取实体关系，Canvas 力导向图可视化溯源") {
                        showKnowledgeGraph = true
                    }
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
                    hubRow(icon: "bolt.horizontal.circle", color: .yellow, title: "端点健康诊断",
                           desc: "多 API 端点延迟探测、健康分、自动故障转移排序") {
                        showEndpointHealth = true
                    }
                    hubRow(icon: "rectangle.on.rectangle.angled", color: .blue, title: "实时活动中心",
                           desc: "动态岛/锁屏卡片模拟预览、状态机时间轴、配置") {
                        showLiveActivity = true
                    }
                    hubRow(icon: "waveform", color: .purple, title: "实时音频示波器",
                           desc: "麦克风采集，频谱/波形 Canvas 自绘，冻结帧对比") {
                        showAudioScope = true
                    }
                    hubRow(icon: "brain", color: .indigo, title: "习惯学习",
                           desc: "本地增量学习常用主题与时段，生成个性化场景推荐") {
                        showHabits = true
                    }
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

                Section("效率工具") {
                    hubRow(icon: "rectangle.on.rectangle", color: .cyan, title: "小组件设计器",
                           desc: "仿真桌面/锁屏小组件，配置主题配色与内容，导出配置 JSON") {
                        showWidgetStudio = true
                    }
                    hubRow(icon: "doc.text.magnifyingglass", color: .indigo, title: "代码导航",
                           desc: "提取代码符号大纲、搜索跳转、引用统计与复杂度分析") {
                        showCodeNavigator = true
                    }
                    hubRow(icon: "command", color: .purple, title: "命令面板",
                           desc: "Cmd+K 风格全局搜索，快速跳转功能/会话与快捷操作") {
                        showCommandPalette = true
                    }
                    hubRow(icon: "timer", color: .orange, title: "专注番茄钟",
                           desc: "可调节专注/休息循环、统计今日时长、标签与历史记录") {
                        showFocusTimer = true
                    }
                    hubRow(icon: "flask", color: .pink, title: "Prompt 实验室",
                           desc: "模板变量填充、A/B 版本对比、评分与历史记录") {
                        showPromptLab = true
                    }
                    hubRow(icon: "waveform.path.ecg", color: .mint, title: "实时双语字幕",
                           desc: "麦克风实时转写字幕、双语对照、样式设置与 SRT 导出") {
                        showLiveCaptions = true
                    }
                }

// [已隐藏-生活娱乐]                 Section("生活与效率") {
// [已隐藏-生活娱乐]                     hubRow(icon: "location.circle", color: .red, title: "位置智能",
// [已隐藏-生活娱乐]                            desc: "常用地点收藏、地理围栏、进出事件时间线") {
// [已隐藏-生活娱乐]                         showLocation = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "calendar.badge.clock", color: .blue, title: "日历日程",
// [已隐藏-生活娱乐]                            desc: "系统日程时间线、今日概览、冲突检测（演示模式可用）") {
// [已隐藏-生活娱乐]                         showCalendar = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "lock.shield", color: .green, title: "密码安全箱",
// [已隐藏-生活娱乐]                            desc: "随机密码生成、强度评估、加密本地密码库") {
// [已隐藏-生活娱乐]                         showPassword = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "book.closed", color: .orange, title: "时间轴日记",
// [已隐藏-生活娱乐]                            desc: "日记与心情追踪、连续打卡、心情统计、JSON 导出") {
// [已隐藏-生活娱乐]                         showJournal = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "function", color: .purple, title: "科学计算",
// [已隐藏-生活娱乐]                            desc: "表达式求值器、六类单位换算、计算历史") {
// [已隐藏-生活娱乐]                         showMath = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                 }

                Section("创作与工具") {
                    hubRow(icon: "speaker.wave.2", color: .indigo, title: "长文朗读器",
                           desc: "多语音/语速音调、逐句高亮、播放队列与朗读历史") {
                        showSpeech = true
                    }
                    hubRow(icon: "wand.and.stars", color: .purple, title: "生图提示词工坊",
                           desc: "结构化词条组合、模板复用、AI 润色、一键复制") {
                        showForge = true
                    }
                    hubRow(icon: "regexkit", color: .pink, title: "正则调试器",
                           desc: "实时匹配高亮、捕获组列表、常用正则库、语法速查") {
                        showRegex = true
                    }
                    hubRow(icon: "square.grid.2x2", color: .cyan, title: "小组件实验室",
                           desc: "多尺寸小组件与动态岛形态模拟、主题切换、配置导出") {
                        showWidgetLab = true
                    }
                    hubRow(icon: "link.circle", color: .mint, title: "深链管理器",
                           desc: "URL Scheme 模板、参数填充解析、二维码生成与测试唤起") {
                        showDeepLink = true
                    }
                }

// [已隐藏-生活娱乐]                 Section("生活记录") {
// [已隐藏-生活娱乐]                     hubRow(icon: "wallet.bifold", color: .green, title: "个人记账簿",
// [已隐藏-生活娱乐]                            desc: "收支流水、分类统计、月度汇总与预算提醒") {
// [已隐藏-生活娱乐]                         showLedger = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "mindmap", color: .purple, title: "思维导图",
// [已隐藏-生活娱乐]                            desc: "树状节点编辑、大纲/图形双视图、折叠与导出") {
// [已隐藏-生活娱乐]                         showMindMap = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "trophy", color: .orange, title: "比赛计分板",
// [已隐藏-生活娱乐]                            desc: "多队计分、加减分档位、计时器与比赛历史") {
// [已隐藏-生活娱乐]                         showScore = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "dice", color: .pink, title: "抽签决策",
// [已隐藏-生活娱乐]                            desc: "转盘抽取、不重复模式、抛硬币掷骰与历史") {
// [已隐藏-生活娱乐]                         showDecision = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "textformat.size", color: .blue, title: "字体实验室",
// [已隐藏-生活娱乐]                            desc: "系统字体预览、字号字重调节、预设样式与收藏") {
// [已隐藏-生活娱乐]                         showTypeLab = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                 }

// [已隐藏-生活娱乐]                 Section("更多工具") {
// [已隐藏-生活娱乐]                     hubRow(icon: "camera.filters", color: .cyan, title: "照片水印",
// [已隐藏-生活娱乐]                            desc: "文字/图片水印叠加、九宫格定位、平铺与导出相册") {
// [已隐藏-生活娱乐]                         showWatermark = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "calendar.badge.exclamationmark", color: .red, title: "纪念日倒计时",
// [已隐藏-生活娱乐]                            desc: "正数/倒数日、置顶分类、周年计算与临近提醒") {
// [已隐藏-生活娱乐]                         showMilestone = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "dollarsign.circle", color: .mint, title: "汇率换算",
// [已隐藏-生活娱乐]                            desc: "多币种实时汇率（离线兜底）、快速交换与历史") {
// [已隐藏-生活娱乐]                         showCurrency = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "calendar.day.timeline.leading", color: .indigo, title: "时间块规划",
// [已隐藏-生活娱乐]                            desc: "一日时间轴排布、冲突检测、完成度与模板套用") {
// [已隐藏-生活娱乐]                         showPlanner = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "cube.transparent", color: .yellow, title: "骰子实验室",
// [已隐藏-生活娱乐]                            desc: "多面骰翻滚动画、点数统计与分布图") {
// [已隐藏-生活娱乐]                         showDice = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                 }

                Section(" round6 新能力") {
                    hubRow(icon: "hand.draw", color: .pink, title: "手势轨迹录放",
                           desc: "录制触摸轨迹、倍速回放、导出 SVG 与 JSON") {
                        showGestureRecorder = true
                    }
                    hubRow(icon: "circle.circle", color: .cyan, title: "进度动画工坊",
                           desc: "环形/线性/波浪/点阵四形态进度件与参数调节") {
                        showProgressMotion = true
                    }
                    hubRow(icon: "square.grid.3x3.fill", color: .green, title: "习惯打卡热力图",
                           desc: "GitHub 风格年度热力图、连续天数与完成率统计") {
                        showHabitHeatmap = true
                    }
                    hubRow(icon: "target", color: .indigo, title: "OKR 目标追踪",
                           desc: "季度目标与关键结果、进度更新与报告导出") {
                        showOKR = true
                    }
                    hubRow(icon: "network", color: .orange, title: "HTTP 请求调试台",
                           desc: "构造请求查看响应、集合管理、内置匿名 API 预设") {
                        showHTTPDebugger = true
                    }
                    hubRow(icon: "link.badge.plus", color: .purple, title: "提示词链式编排",
                           desc: "多个提示词节点串联，输出注入下一步，接匿名 API") {
                        showPromptChain = true
                    }
                    hubRow(icon: "photo.badge.viewfinder", color: .pink, title: "图像问答工作坊",
                           desc: "选图本地分析生成描述，围绕图片提问与历史记录") {
                        showImageQA = true
                    }
                    hubRow(icon: "theatermasks", color: .red, title: "AI 角色扮演剧场",
                           desc: "多角色按剧本轮流发言、情绪标签、导出 Markdown 剧本") {
                        showRolePlay = true
                    }
                    hubRow(icon: "doc.badge.gearshape", color: .teal, title: "OpenAPI 设计器",
                           desc: "端点设计、Mock 预览、OpenAPI 3.0 导出与示例数据生成") {
                        showOpenAPI = true
                    }
                    hubRow(icon: "bell.badge", color: .yellow, title: "智能提醒台",
                           desc: "定时/重复本地提醒、权限管理、锁屏卡片样式预览") {
                        showNotificationHub = true
                    }
                    hubRow(icon: "waveform.path.ecg.rectangle", color: .purple, title: "弹簧动效实验室",
                           desc: "质量/刚度/阻尼参数实验、回弹预览与位移曲线对比") {
                        showSpringLab = true
                    }
                    hubRow(icon: "cloud", color: .cyan, title: "词云生成器",
                           desc: "中英文分词词频统计、螺旋布局词云与 SVG 导出") {
                        showWordCloud = true
                    }
                    hubRow(icon: "leaf", color: .green, title: "番茄森林",
                           desc: "专注时长养成虚拟森林、成就徽章与连续天数") {
                        showFocusForest = true
                    }
                    hubRow(icon: "key.fill", color: .orange, title: "密码强度审计",
                           desc: "密码熵值评分、安全随机生成、口令短语与批量审计") {
                        showPasswordAudit = true
                    }
                    hubRow(icon: "arrow.left.arrow.right", color: .mint, title: "全能单位换算",
                           desc: "存储/速度/压力/能量等十类换算、快捷对与自定义规则") {
                        showUnitConverter = true
                    }
                    hubRow(icon: "video.badge.waveform", color: .red, title: "视频剪辑工作台",
                           desc: "选视频读元信息抽帧、剪辑点区间管理与时间轴可视化") {
                        showVideoCut = true
                    }
                    hubRow(icon: "rectangle.on.rectangle", color: .blue, title: "无限白板",
                           desc: "可平移缩放画布上的便签、连接线、自由布局与导出") {
                        showWhiteboard = true
                    }
                    hubRow(icon: "highlighter", color: .yellow, title: "文本批注工作台",
                           desc: "选区高亮批注、关键词统计、跳转与 Markdown 导出") {
                        showAnnotation = true
                    }
                    hubRow(icon: "paintpalette", color: .pink, title: "色彩搭配工坊",
                           desc: "五色规则配色、HEX/RGB/HSL 互转、WCAG 对比度检测") {
                        showColorHarmony = true
                    }
                    hubRow(icon: "calendar.badge.plus", color: .teal, title: "日历订阅管理",
                           desc: "ics 订阅源管理、事件解析与标准 ics 导出") {
                        showCalendarSub = true
                    }
                }

                Section("智能体与生态") {
                    hubRow(icon: "person.2.wave.2", color: .teal, title: "多 Agent 协作",
                           desc: "研究员/批评家/综合者分工协作、辩论投票、结果综合") {
                        showMultiAgent = true
                    }
                    hubRow(icon: "speaker.wave.3", color: .indigo, title: "Siri 与快捷指令",
                           desc: "App Intents 联动，Siri 语音发消息/切角色/查知识库") {
                        showSiriIntents = true
                    }
                    hubRow(icon: "character.bubble", color: .blue, title: "AI 翻译工作台",
                           desc: "语言检测、术语表、翻译记忆库与双语对照阅读") {
                        showTranslation = true
                    }
                    hubRow(icon: "heart.text.square", color: .red, title: "健康数据洞察",
                           desc: "读取步数/心率/睡眠趋势，生成健康建议（只读）") {
                        showHealthInsights = true
                    }
                }

                Section("灵感实验室") {
                    hubRow(icon: "waveform.path.ecg.rectangle", color: .purple, title: "触感编排实验室",
                           desc: "CoreHaptics 自定义震动序列设计、预设触感与时间轴编辑") {
                        showHapticLab = true
                    }
                    hubRow(icon: "doc.text.magnifyingglass", color: .blue, title: "文档摘要工作台",
                           desc: "本地抽取式摘要、要点提取与关键词，可选 AI 增强") {
                        showDocSum = true
                    }
                    hubRow(icon: "arrow.triangle.swap", color: .orange, title: "算法可视化实验室",
                           desc: "冒泡/快排等排序步骤动画、单步回放与复杂度说明") {
                        showAlgorithmLab = true
                    }
                    hubRow(icon: "barcode.viewfinder", color: .green, title: "条码工坊",
                           desc: "生成二维码/条形码、扫码解码、历史与分享") {
                        showBarcode = true
                    }
                    hubRow(icon: "paintpalette", color: .pink, title: "情绪调色盘",
                           desc: "8 种情绪记录、色彩色卡、趋势统计与温和建议") {
                        showMoodPalette = true
                    }
                    hubRow(icon: "point.3.connected.trianglepath.dotted", color: .indigo, title: "Git 提交图演练场",
                           desc: "提交 DAG 可视化、分支泳道与命令速查") {
                        showGitGraph = true
                    }
                    hubRow(icon: "bolt.horizontal", color: .yellow, title: "提示词对战",
                           desc: "两个提示词同题 PK、投票评分与胜率统计") {
                        showPromptDuel = true
                    }
                    hubRow(icon: "doc.viewfinder", color: .blue, title: "文档扫描台",
                           desc: "相册选图本地 OCR 识别、全文搜索与 Markdown 导出") {
                        showDocScan = true
                    }
                    hubRow(icon: "headphones.circle", color: .purple, title: "音频播客盒",
                           desc: "音频播放队列、倍速、睡眠定时与播放历史") {
                        showPodcast = true
                    }
                    hubRow(icon: "rectangle.3.group", color: .teal, title: "视差画廊",
                           desc: "3D 卡片堆叠、拖拽视差、弹簧回弹与主题切换") {
                        showParallax = true
                    }
                }

                Section("灵感工坊·续") {
                    hubRow(icon: "square.grid.3x3.fill", color: .indigo, title: "数独解谜器",
                           desc: "三档难度、冲突检测、提示撤销与计时续玩") {
                        showSudoku = true
                    }
                    hubRow(icon: "rectangle.on.rectangle.angled", color: .blue, title: "抽认卡学习",
                           desc: "翻转卡片、艾宾浩斯间隔重复、卡组导入导出") {
                        showFlashcard = true
                    }
                    hubRow(icon: "link", color: .purple, title: "双链笔记",
                           desc: "[[双链]]跳转、反向链接、轻量 Markdown 与搜索") {
                        showNotes = true
                    }
                    hubRow(icon: "doc.badge.gearshape", color: .green, title: "AI 周报工作台",
                           desc: "工作条目汇总、结构化周报与 AI 润色") {
                        showWeekly = true
                    }
                    hubRow(icon: "stopwatch", color: .orange, title: "秒表计时实验室",
                           desc: "高精度秒表计圈、自定义倒计时与历史") {
                        showStopwatch = true
                    }
                    hubRow(icon: "globe", color: .cyan, title: "世界时钟",
                           desc: "全球城市实时时间、时差昼夜与时区换算") {
                        showWorldClock = true
                    }
                    hubRow(icon: "dot.radiowaves.left.and.right", color: .red, title: "摩斯电码工具",
                           desc: "编解码、节奏播放与完整码表查询") {
                        showMorse = true
                    }
                    hubRow(icon: "number", color: .mint, title: "进制转换大师",
                           desc: "二八十十六进制互转、Unicode 码点、位运算演示") {
                        showRadix = true
                    }
                    hubRow(icon: "wind", color: .teal, title: "呼吸引导",
                           desc: "4-7-8/箱式呼吸动画引导与会话统计") {
                        showBreathing = true
                    }
                    hubRow(icon: "book.fill", color: .brown, title: "阅读追踪器",
                           desc: "书架管理、阅读进度统计与月度目标") {
                        showReading = true
                    }
                }

                Section("round9 新能力") {
                    hubRow(icon: "square.grid.3x3", color: .pink, title: "磁吸网格布局",
                           desc: "拖拽卡片磁吸对齐、弹簧回弹、网格参数调节与布局导出") {
                        showMagneticGrid = true
                    }
                    hubRow(icon: "magnifyingglass.circle", color: .blue, title: "AI 联网搜索台",
                           desc: "搜索式问答、历史收藏分类、离线降级与关键词检索") {
                        showAISearchDesk = true
                    }
                    hubRow(icon: "paintpalette.fill", color: .purple, title: "情绪色彩分析",
                           desc: "文字情绪识别、情绪色卡、强度分布与历史趋势") {
                        showEmotionTone = true
                    }
                    hubRow(icon: "handshake.fill", color: .orange, title: "习惯契约打卡",
                           desc: "奖惩契约、连续打卡、积分结算与日历热力回顾") {
                        showHabitPact = true
                    }
                    hubRow(icon: "checkmark.seal", color: .green, title: "API 契约测试台",
                           desc: "接口契约断言、批量校验、文档生成与 JSON 导入导出") {
                        showAPIContractLab = true
                    }
                    hubRow(icon: "bolt.badge.clockwise", color: .teal, title: "快捷指令编排",
                           desc: "节点式动作链编排、触发器与顺序试运行日志") {
                        showShortcutFlow = true
                    }
                    hubRow(icon: "rectangle.grid.2x2.fill", color: .indigo, title: "可定制仪表盘",
                           desc: "部件化卡片拖拽排序、多种图表与主题配置") {
                        showDashBoardForge = true
                    }
                    hubRow(icon: "chart.bar.doc.horizontal", color: .mint, title: "加权决策矩阵",
                           desc: "多方案多准则加权评分、方案排序与敏感性分析") {
                        showDecisionMatrix = true
                    }
                    hubRow(icon: "text.badge.star", color: .cyan, title: "动态模板引擎",
                           desc: "{{变量}}占位符渲染、变量检测、批量生成与历史") {
                        showTemplateEngine = true
                    }
                    hubRow(icon: "airplane", color: .red, title: "多日行程规划",
                           desc: "多日行程、打包清单、预算汇总与时间线冲突提示") {
                        showTripPlanner = true
                    }
                }

                Section("round9 续·新能力") {
                    hubRow(icon: "mic.circle", color: .red, title: "语音速记本",
                           desc: "语音转文字速记、编辑整理、标签检索与导出") {
                        showVoiceNotes = true
                    }
                    hubRow(icon: "key.fill", color: .green, title: "高级密码生成器",
                           desc: "可配置随机密码、熵值强度、口令短语与批量生成") {
                        showPasswordForge = true
                    }
                    hubRow(icon: "doc.text", color: .blue, title: "Markdown 写作台",
                           desc: "实时预览、大纲跳转、字数统计与多文档管理") {
                        showMarkdownStudio = true
                    }
                    hubRow(icon: "figure.mind.and.body", color: .purple, title: "正念冥想计时",
                           desc: "冥想计时、呼吸引导、背景音与心情会话统计") {
                        showMeditationTimer = true
                    }
                    hubRow(icon: "ruler", color: .orange, title: "科学单位换算大师",
                           desc: "11 类物理单位、自定义公式、批量换算表与历史") {
                        showUnitMaster = true
                    }
                    hubRow(icon: "photo.stack", color: .pink, title: "回忆相册",
                           desc: "按时间线组织回忆、那年今天回顾与心情地点标记") {
                        showMemoryAlbum = true
                    }
                    hubRow(icon: "curlybraces", color: .cyan, title: "JSON 工作台",
                           desc: "美化校验、转 Swift 模型、keypath 查询与树形浏览") {
                        showJSONWorkbench = true
                    }
                    hubRow(icon: "lightbulb.fill", color: .yellow, title: "每日灵感卡",
                           desc: "每日一签、分类语录库、心情匹配与 AI 定制灵感") {
                        showDailyInspire = true
                    }
                    hubRow(icon: "chart.bar.fill", color: .indigo, title: "专注统计看板",
                           desc: "专注会话记录、分类占比、时段热力与目标达成率") {
                        showFocusStats = true
                    }
                }

                Section("round10 新能力") {
                    hubRow(icon: "circles.hexagongrid.fill", color: .cyan, title: "涟漪物理画布",
                           desc: "点击拖拽生成物理涟漪、实时调参、雨滴模式与图片导出") {
                        showRippleCanvas = true
                    }
                    hubRow(icon: "rectangle.on.rectangle.angled", color: .purple, title: "3D 翻转卡片画廊",
                           desc: "3D 翻面动画、正反面内容、搜索收藏与批量翻牌") {
                        showFlipCardGallery = true
                    }
                    hubRow(icon: "curlybraces.square", color: .green, title: "AI 结构化 Schema 构建器",
                           desc: "表单生成 JSON Schema、system prompt、反向导入与样例校验") {
                        showSchemaBuilder = true
                    }
                    hubRow(icon: "wrench.and.screwdriver.fill", color: .orange, title: "Function Calling 编排台",
                           desc: "声明工具 JSON Schema、参数校验、模拟调用时间线与工具 prompt") {
                        showToolCallDesigner = true
                    }
                    hubRow(icon: "trophy.fill", color: .yellow, title: "成就勋章系统",
                           desc: "12 枚勋章、等级进度环、解锁动画与演示数据注入") {
                        showAchievementVault = true
                    }
                    hubRow(icon: "cloud.sun.rain.fill", color: .blue, title: "心情气象日历",
                           desc: "每日心情气象图、月度日历、情绪趋势与周报导出") {
                        showMoodWeather = true
                    }
                    hubRow(icon: "chevron.left.forwardslash.chevron.right", color: .mint, title: "SwiftUI 代码生成器",
                           desc: "表单配置 14 种组件、实时生成高亮源码、片段库与导出") {
                        showSwiftUISnippetGen = true
                    }
                    hubRow(icon: "arrow.triangle.merge", color: .red, title: "代码合并冲突解决器",
                           desc: "解析冲突标记、逐块四选一、进度校验与结果导出") {
                        showMergeConflictResolver = true
                    }
                    hubRow(icon: "doc.badge.gearshape", color: .indigo, title: "PDF 页面工作台",
                           desc: "PDF 导入生成、缩略图网格、删页旋转重排与批注导出") {
                        showPDFStudio = true
                    }
                    hubRow(icon: "app.badge.fill", color: .pink, title: "应用图标生成器",
                           desc: "纯代码绘制渐变图标、符号文字装饰、多尺寸预览与导出") {
                        showAppIconStudio = true
                    }
                }

// [已隐藏-生活娱乐]                 Section("round10 续·新能力") {
// [已隐藏-生活娱乐]                     hubRow(icon: "cup.and.saucer.fill", color: .brown, title: "咖啡手冲计时器",
// [已隐藏-生活娱乐]                            desc: "四种手冲方案分段注水、粉水比换算、冲煮日志与评分") {
// [已隐藏-生活娱乐]                         showBrewTimer = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "book.closed.fill", color: .orange, title: "菜谱管理",
// [已隐藏-生活娱乐]                            desc: "菜谱库、分步做饭模式、购物清单合并与今天吃什么") {
// [已隐藏-生活娱乐]                         showRecipeBox = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "qrcode", color: .indigo, title: "艺术二维码设计器",
// [已隐藏-生活娱乐]                            desc: "二维码矩阵采样、圆点渐变重绘、中心 Logo 与样式预设") {
// [已隐藏-生活娱乐]                         showArtQR = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "eye.circle", color: .blue, title: "色觉模拟实验室",
// [已隐藏-生活娱乐]                            desc: "三类色盲模拟、WCAG 对比度判定、区分度诊断与无障碍报告") {
// [已隐藏-生活娱乐]                         showColorBlindLab = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "book.journaled.fill", color: .purple, title: "小说世界观设定库",
// [已隐藏-生活娱乐]                            desc: "六类设定条目、关联高亮、事件时间线与 AI 设定生成") {
// [已隐藏-生活娱乐]                         showWorldBuilder = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "character.book.closed.fill", color: .red, title: "诗词成语积累卡",
// [已隐藏-生活娱乐]                            desc: "诗词成语卡片、每日一签、翻面复习、填空挑战与 AI 赏析") {
// [已隐藏-生活娱乐]                         showPoetryDeck = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "maze.fill", color: .green, title: "迷宫算法实验室",
// [已隐藏-生活娱乐]                            desc: "DFS/Kruskal/Prim 迷宫生成动画、BFS/A* 寻路与算法对比") {
// [已隐藏-生活娱乐]                         showMazeLab = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "moon.circle.fill", color: .cyan, title: "农历节气日历",
// [已隐藏-生活娱乐]                            desc: "农历换算月历、24 节气、传统节日、干支生肖与黄历卡") {
// [已隐藏-生活娱乐]                         showLunarCalendar = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "metronome", color: .mint, title: "音乐节拍器",
// [已隐藏-生活娱乐]                            desc: "BPM 调节、拍号重音、Tap Tempo、摆锤动画与渐快练习") {
// [已隐藏-生活娱乐]                         showMetronome = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                     hubRow(icon: "music.note.list", color: .pink, title: "歌单与播放队列",
// [已隐藏-生活娱乐]                            desc: "歌单 CRUD、曲目排序、音乐库接入、智能歌单与统计") {
// [已隐藏-生活娱乐]                         showPlaylistMaker = true
// [已隐藏-生活娱乐]                     }
// [已隐藏-生活娱乐]                 }

                Section("round11 新能力") {
                    hubRow(icon: "square.on.circle", color: .cyan, title: "液态玻璃材质实验室",
                           desc: "厚度/折射/饱和度实时调节、拖拽折射高光、悬浮预览与预设保存") {
                        showGlassMaterialLab = true
                    }
                    hubRow(icon: "bolt.circle.fill", color: .orange, title: "AI 工具市场",
                           desc: "声明式工具目录、自然语言智能匹配、调用模拟、收藏与历史") {
                        showToolBazaarLab = true
                    }
                    hubRow(icon: "rectangle.on.rectangle.angled", color: .purple, title: "多模态内容工作台",
                           desc: "文字/图片/音频编排成简报、AI 综合分析、标签与 SEO 关键词") {
                        showMultimodalStudio = true
                    }
                    hubRow(icon: "bed.double.fill", color: .indigo, title: "睡眠节奏实验室",
                           desc: "睡眠时段记录、跨午夜时长、7 日柱状图与 AI 个性化建议") {
                        showSleepRhythmLab = true
                    }
                    hubRow(icon: "terminal", color: .green, title: "SQL 道场",
                           desc: "内置迷你 SQL 引擎、6 道闯关、自动判题与 AI 中文讲解") {
                        showSQLDojo = true
                    }
                    hubRow(icon: "arrow.right.arrow.left.circle", color: .mint, title: "快捷指令编排预览",
                           desc: "动作链可视化编排、参数编辑、模拟运行日志与 JSON 导出") {
                        showShortcutFlowLab = true
                    }
                    hubRow(icon: "sparkles.rectangle.stack.fill", color: .blue, title: "粒子引力画布",
                           desc: "Canvas 粒子场、拖拽引力/排斥、参数调节与快照存档") {
                        showParticleFieldLab = true
                    }
                    hubRow(icon: "text.cursor", color: .red, title: "流式渲染实验室",
                           desc: "打字机流式调试、暂停/打断/重放、Markdown 增量与吞吐统计") {
                        showStreamRenderLab = true
                    }
                    hubRow(icon: "circle.circle.fill", color: .yellow, title: "人生平衡轮盘",
                           desc: "8 维雷达评分、目标对比、失衡诊断与一周改进建议") {
                        showLifeBalanceWheel = true
                    }
                    hubRow(icon: "heart.text.square.fill", color: .teal, title: "代码健康度体检站",
                           desc: "行数/注释率/圈复杂度/重复检测、健康评分与 AI 点评") {
                        showCodeHealthLab = true
                    }
                }

                Section("round11 续·新能力") {
                    hubRow(icon: "circle.grid.3x3.fill", color: .purple, title: "九宫格手势实验室",
                           desc: "手势密码设置/验证、轨迹动画、强度可视化与容错锁定") {
                        showGesturePatternLab = true
                    }
                    hubRow(icon: "dollarsign.circle.fill", color: .green, title: "AI Token 成本估算器",
                           desc: "本地 token 粗估、7 家模型单价对比、批量/月度成本与省钱建议") {
                        showTokenCostLab = true
                    }
                    hubRow(icon: "checkmark.shield.fill", color: .blue, title: "AI 事实核查台",
                           desc: "声明拆解、逐条可信度评级、综合可信分与核查历史") {
                        showFactCheckLab = true
                    }
                    hubRow(icon: "waveform.path.ecg", color: .red, title: "语音朗读调音台",
                           desc: "语速/音调/音量/停顿调节、系统声音、文本高亮跟随与方案保存") {
                        showVoiceTuneLab = true
                    }
                    hubRow(icon: "paintpalette.fill", color: .pink, title: "色彩性格测试",
                           desc: "色卡偏好测试、四维性格画像、雷达解读与 AI 深度分析") {
                        showColorPersonaLab = true
                    }
                    hubRow(icon: "clock.badge.checkmark.fill", color: .orange, title: "昼夜节律优化器",
                           desc: "24 小时精力曲线、最佳工作/小憩/运动时间窗与个性化建议") {
                        showCircadianLab = true
                    }
                    hubRow(icon: "doc.text.magnifyingglass", color: .indigo, title: "代码注释生成器",
                           desc: "解析函数签名、DocC/JSDoc/docstring 骨架、一键复制与 AI 优化") {
                        showDocGenLab = true
                    }
                    hubRow(icon: "chart.bar.xaxis", color: .mint, title: "查询结果图表工坊",
                           desc: "CSV 解析、柱状/折线/面积/饼图、配色标注与图片导出") {
                        showChartStudioLab = true
                    }
                    hubRow(icon: "folder.badge.gearshape", color: .cyan, title: "文件快速操作台",
                           desc: "文件导入、批量重命名、Base64 转换、统计、分享导出与历史") {
                        showFileOpsLab = true
                    }
                    hubRow(icon: "rectangle.grid.2x2.fill", color: .yellow, title: "小组件布局预览器",
                           desc: "小/中/大尺寸、部件拖拽重排、主题配置与 JSON 导出") {
                        showWidgetLayoutLab = true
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
            .sheet(isPresented: $showFluidMotion) { FluidGlassMotionLabView() }
            .sheet(isPresented: $showBudgetRing) { BudgetRingDashboardView() }
            .sheet(isPresented: $showDevToolbox) { DeveloperToolboxView() }
            .sheet(isPresented: $showAudioScope) { AudioScopeView() }
            .sheet(isPresented: $showHabits) { HabitInsightsView(sessions: vm.sessions) }
            .sheet(isPresented: $showPipeline) { PipelineWorkbenchView() }
            .sheet(isPresented: $showLiveActivity) { DSHActivityHubView() }
            .sheet(isPresented: $showKnowledgeGraph) { KnowledgeGraphView() }
            .sheet(isPresented: $showDataGovernance) { DataGovernanceView() }
            .sheet(isPresented: $showEndpointHealth) { EndpointHealthView() }
            .sheet(isPresented: $showWidgetStudio) { WidgetStudioView() }
            .sheet(isPresented: $showCodeNavigator) { CodeNavigatorView() }
            .sheet(isPresented: $showCommandPalette) { CommandPaletteView(sessions: vm.sessions.map { CmdPaletteSession(id: $0.id.uuidString, title: $0.title, updatedAt: "") }, onCommand: { _ in }) }
            .sheet(isPresented: $showFocusTimer) { FocusTimerView() }
            .sheet(isPresented: $showPromptLab) { PromptLabView() }
            .sheet(isPresented: $showSiriIntents) { SiriIntentsHubView() }
            .sheet(isPresented: $showMultiAgent) { MultiAgentStudioView() }
            .sheet(isPresented: $showLiveCaptions) { LiveCaptionsView() }
            .sheet(isPresented: $showTranslation) { TranslationWorkbenchView() }
            .sheet(isPresented: $showHealthInsights) { HealthInsightsView() }
            .sheet(isPresented: $showLocation) { LocationIntelligenceView() }
            .sheet(isPresented: $showCalendar) { CalendarAgendaView() }
            .sheet(isPresented: $showPassword) { PasswordVaultView() }
            .sheet(isPresented: $showJournal) { TimelineJournalView() }
            .sheet(isPresented: $showMath) { MathStudioView() }
            .sheet(isPresented: $showSpeech) { SpeechReaderView() }
            .sheet(isPresented: $showForge) { PromptForgeView() }
            .sheet(isPresented: $showRegex) { RegexWorkbenchView() }
            .sheet(isPresented: $showWidgetLab) { WidgetLabView() }
            .sheet(isPresented: $showDeepLink) { DeepLinkStudioView() }
            .sheet(isPresented: $showLedger) { ExpenseLedgerView() }
            .sheet(isPresented: $showMindMap) { MindMapStudioView() }
            .sheet(isPresented: $showScore) { ScoreBoardView() }
            .sheet(isPresented: $showDecision) { DecisionPickerView() }
            .sheet(isPresented: $showTypeLab) { TypeLabView() }
            .sheet(isPresented: $showWatermark) { WatermarkStudioView() }
            .sheet(isPresented: $showMilestone) { MilestoneCountdownView() }
            .sheet(isPresented: $showCurrency) { CurrencyConverterView() }
            .sheet(isPresented: $showPlanner) { DayPlannerView() }
            .sheet(isPresented: $showDice) { DiceLabView() }
            .sheet(isPresented: $showGestureRecorder) { GestureRecorderView() }
            .sheet(isPresented: $showProgressMotion) { ProgressMotionView() }
            .sheet(isPresented: $showHabitHeatmap) { HabitHeatmapView() }
            .sheet(isPresented: $showOKR) { OKRTrackerView() }
            .sheet(isPresented: $showHTTPDebugger) { HTTPDebuggerView() }
            .sheet(isPresented: $showPromptChain) { PromptChainView() }
            .sheet(isPresented: $showImageQA) { ImageQAView() }
            .sheet(isPresented: $showRolePlay) { RolePlayTheaterView() }
            .sheet(isPresented: $showOpenAPI) { OpenAPIDesignerView() }
            .sheet(isPresented: $showNotificationHub) { NotificationHubView() }
            .sheet(isPresented: $showSpringLab) { SpringLabView() }
            .sheet(isPresented: $showWordCloud) { WordCloudStudioView() }
            .sheet(isPresented: $showFocusForest) { FocusForestView() }
            .sheet(isPresented: $showPasswordAudit) { PasswordAuditView() }
            .sheet(isPresented: $showUnitConverter) { UnitConverterProView() }
            .sheet(isPresented: $showVideoCut) { VideoCutStudioView() }
            .sheet(isPresented: $showWhiteboard) { WhiteboardView() }
            .sheet(isPresented: $showAnnotation) { AnnotationWorkbenchView() }
            .sheet(isPresented: $showColorHarmony) { ColorHarmonyView() }
            .sheet(isPresented: $showCalendarSub) { CalendarSubscriberView() }
            .sheet(isPresented: $showHapticLab) { HapticLabView() }
            .sheet(isPresented: $showDocSum) { DocSummarizerView() }
            .sheet(isPresented: $showAlgorithmLab) { AlgorithmLabView() }
            .sheet(isPresented: $showBarcode) { BarcodeStudioView() }
            .sheet(isPresented: $showMoodPalette) { MoodPaletteView() }
            .sheet(isPresented: $showGitGraph) { GitGraphLabView() }
            .sheet(isPresented: $showPromptDuel) { PromptDuelView() }
            .sheet(isPresented: $showDocScan) { DocScanView() }
            .sheet(isPresented: $showPodcast) { PodcastView() }
            .sheet(isPresented: $showParallax) { ParallaxGalleryView() }
            .sheet(isPresented: $showSudoku) { SudokuView() }
            .sheet(isPresented: $showFlashcard) { FlashcardView() }
            .sheet(isPresented: $showNotes) { LinkedNotesView() }
            .sheet(isPresented: $showWeekly) { WeeklyReportView() }
            .sheet(isPresented: $showStopwatch) { StopwatchView() }
            .sheet(isPresented: $showWorldClock) { WorldClockView() }
            .sheet(isPresented: $showMorse) { MorseView() }
            .sheet(isPresented: $showRadix) { RadixView() }
            .sheet(isPresented: $showBreathing) { BreathingView() }
            .sheet(isPresented: $showReading) { ReadingView() }
            .sheet(isPresented: $showMagneticGrid) { MagneticGridView() }
            .sheet(isPresented: $showAISearchDesk) { AISearchDeskView() }
            .sheet(isPresented: $showEmotionTone) { EmotionToneView() }
            .sheet(isPresented: $showHabitPact) { HabitPactView() }
            .sheet(isPresented: $showAPIContractLab) { APIContractLabView() }
            .sheet(isPresented: $showShortcutFlow) { ShortcutFlowView() }
            .sheet(isPresented: $showDashBoardForge) { DashBoardForgeView() }
            .sheet(isPresented: $showDecisionMatrix) { DecisionMatrixView() }
            .sheet(isPresented: $showTemplateEngine) { TemplateEngineView() }
            .sheet(isPresented: $showTripPlanner) { TripPlannerView() }
            .sheet(isPresented: $showVoiceNotes) { VoiceNotesView() }
            .sheet(isPresented: $showPasswordForge) { PasswordForgeView() }
            .sheet(isPresented: $showMarkdownStudio) { MarkdownStudioView() }
            .sheet(isPresented: $showMeditationTimer) { MeditationTimerView() }
            .sheet(isPresented: $showUnitMaster) { UnitMasterView() }
            .sheet(isPresented: $showMemoryAlbum) { MemoryAlbumView() }
            .sheet(isPresented: $showJSONWorkbench) { JSONWorkbenchView() }
            .sheet(isPresented: $showDailyInspire) { DailyInspireView() }
            .sheet(isPresented: $showFocusStats) { FocusStatsView() }
            .sheet(isPresented: $showRippleCanvas) { RippleCanvasView() }
            .sheet(isPresented: $showFlipCardGallery) { FlipCardGalleryView() }
            .sheet(isPresented: $showSchemaBuilder) { SchemaBuilderView() }
            .sheet(isPresented: $showToolCallDesigner) { ToolCallDesignerView() }
            .sheet(isPresented: $showAchievementVault) { AchievementVaultView() }
            .sheet(isPresented: $showMoodWeather) { MoodWeatherView() }
            .sheet(isPresented: $showSwiftUISnippetGen) { SwiftUISnippetGenView() }
            .sheet(isPresented: $showMergeConflictResolver) { MergeConflictResolverView() }
            .sheet(isPresented: $showPDFStudio) { PDFStudioView() }
            .sheet(isPresented: $showAppIconStudio) { AppIconStudioView() }
            .sheet(isPresented: $showBrewTimer) { BrewTimerView() }
            .sheet(isPresented: $showRecipeBox) { RecipeBoxView() }
            .sheet(isPresented: $showArtQR) { ArtQRView() }
            .sheet(isPresented: $showColorBlindLab) { ColorBlindLabView() }
            .sheet(isPresented: $showWorldBuilder) { WorldBuilderView() }
            .sheet(isPresented: $showPoetryDeck) { PoetryDeckView() }
            .sheet(isPresented: $showMazeLab) { MazeLabView() }
            .sheet(isPresented: $showLunarCalendar) { LunarCalendarView() }
            .sheet(isPresented: $showMetronome) { MetronomeView() }
            .sheet(isPresented: $showPlaylistMaker) { PlaylistMakerView() }
            .sheet(isPresented: $showGlassMaterialLab) { GlassMaterialLabView() }
            .sheet(isPresented: $showToolBazaarLab) { ToolBazaarLabView() }
            .sheet(isPresented: $showMultimodalStudio) { MultimodalStudioView() }
            .sheet(isPresented: $showSleepRhythmLab) { SleepRhythmLabView() }
            .sheet(isPresented: $showSQLDojo) { SQLDojoView() }
            .sheet(isPresented: $showShortcutFlowLab) { ShortcutFlowLabView() }
            .sheet(isPresented: $showParticleFieldLab) { ParticleFieldLabView() }
            .sheet(isPresented: $showStreamRenderLab) { StreamRenderLabView() }
            .sheet(isPresented: $showLifeBalanceWheel) { LifeBalanceWheelView() }
            .sheet(isPresented: $showCodeHealthLab) { CodeHealthLabView() }
            .sheet(isPresented: $showGesturePatternLab) { GesturePatternLabView() }
            .sheet(isPresented: $showTokenCostLab) { TokenCostLabView() }
            .sheet(isPresented: $showFactCheckLab) { FactCheckLabView() }
            .sheet(isPresented: $showVoiceTuneLab) { VoiceTuneLabView() }
            .sheet(isPresented: $showColorPersonaLab) { ColorPersonaLabView() }
            .sheet(isPresented: $showCircadianLab) { CircadianLabView() }
            .sheet(isPresented: $showDocGenLab) { DocGenLabView() }
            .sheet(isPresented: $showChartStudioLab) { ChartStudioLabView() }
            .sheet(isPresented: $showFileOpsLab) { FileOpsLabView() }
            .sheet(isPresented: $showWidgetLayoutLab) { WidgetLayoutLabView() }
            .sheet(isPresented: $showSuperAgent) { SuperAgentView().environmentObject(vm) }
            .sheet(isPresented: $showLocalInference) { LocalInferenceView() }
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
