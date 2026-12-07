// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DSHMobile",
    platforms: [.iOS(.v17)],
    products: [
        .executable(name: "DSHMobile", targets: ["DSHMobile"])
    ],
    targets: [
        .executableTarget(
            name: "DSHMobile",
            path: "DSHMobile",
            exclude: ["Info.plist"],
            resources: [.process("Resources/python_sandbox.html")],
            sources: [
                "DSHMobileApp.swift",
                "Models/Models.swift",
                "Models/ChatViewModel.swift",
                "Services/APIService.swift",
                "Services/BudgetService.swift",
                "Services/ImageUtils.swift",
                "Services/SandboxService.swift",
                "Services/PluginService.swift",
                "Services/KeepAliveService.swift",
                "Services/PythonSandboxService.swift",
                "Services/MemoryService.swift",
                "Services/ZipService.swift",
                "Services/FileAttachmentService.swift",
                "Services/LocalKnowledgeService.swift",
                "Services/ContextCompressor.swift",
                "Services/LocalModelService.swift",
                "Services/MediaDetector.swift",
                "Services/GenerationService.swift",
                "Services/SyntaxHighlighter.swift",
                "Services/SpeechService.swift",
                "Services/OCRService.swift",
                "Services/ThemeService.swift",
                "Services/LockService.swift",
                "Services/KeychainStore.swift",
                "Views/ContentView.swift",
                "Views/SettingsView.swift",
                "Views/KnowledgeView.swift",
                "Views/CameraCaptureView.swift",
                "Views/PluginsView.swift",
                "Views/SandboxView.swift",
                "Views/SessionsView.swift",
                "Views/MediaViews.swift",
                "Views/EndpointsView.swift",
                "Views/LocalModelsView.swift",
                "Views/ApiProfilesView.swift",
                "Views/WasmBrowserView.swift",
                "Views/QuickPhrases.swift",
                "Views/PersonaLibrary.swift",
                "Views/UserProfile.swift",
                "Views/CodeSnippetLibrary.swift",
                "Views/CodeDiffView.swift",
                "Views/CodeActions.swift",
                "Views/LiquidGlassViews.swift",
                "Views/SessionInsightsView.swift",
                "Views/FeaturesHubView.swift",
                "Views/UsageChartsView.swift",
                "Views/UsageChartsFallbackView.swift",
                "Views/MarkdownTableChartView.swift",
                "Views/CodeBlockKit.swift",
                "Views/MarkdownRichText.swift",
                "Views/CodePlayground.swift",
                "Services/UsageHistoryService.swift",
                "Services/UsageChartData.swift"
            ]
        )
    ]
)
