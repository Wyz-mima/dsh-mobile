import SwiftUI
import Foundation
import UIKit
import UniformTypeIdentifiers

// MARK: - 主界面
struct WidgetLabView: View {
    @StateObject private var core = WidgetLabCore()
    @State private var selectedID: UUID?
    @State private var showExport = false
    @State private var exportedText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    islandSection
                    sizeSection
                    gridSection
                    editorSection
                    actionSection
                }
                .padding(16)
            }
            .navigationTitle("小组件实验室")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("导出") {
                        exportedText = core.exportJSON()
                        showExport = true
                    }
                }
            }
            .sheet(isPresented: $showExport) {
                exportSheet
            }
            .onAppear {
                if selectedID == nil {
                    selectedID = core.configs.first?.id
                }
            }
        }
    }

    // MARK: 动态岛模拟器
    private var islandSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "动态岛模拟器", icon: "ellipsis.rectangle")

            WidgetLabIslandView(core: core)

            Picker("形态", selection: islandStateBinding) {
                ForEach(WidgetLabIslandState.allCases) { state in
                    Text(state.name).tag(state)
                }
            }
            .pickerStyle(.segmented)

            DisclosureGroup("编辑动态岛文案") {
                TextField("标题", text: islandTitleBinding)
                    .textFieldStyle(.roundedBorder)
                TextField("消息", text: islandMessageBinding)
                    .textFieldStyle(.roundedBorder)
            }
            .font(.subheadline)
        }
        .padding(16)
        .background(cardBackground)
    }

    // MARK: 尺寸切换
    private var sizeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "小组件尺寸", icon: "square.grid.2x2")

            Picker("尺寸", selection: sizeBinding) {
                ForEach(WidgetLabSize.allCases) { size in
                    Text("\(size.name)号 · \(size.desc)").tag(size)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(16)
        .background(cardBackground)
    }

    // MARK: 小组件网格预览
    private var gridSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "小组件预览（轻点编辑 · 拖动排序）", icon: "rectangle.grid.2x2.fill")

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: core.selectedSize.gridMinWidth), spacing: 14)],
                spacing: 14
            ) {
                ForEach(core.configs) { config in
                    WidgetLabCardView(
                        config: config,
                        theme: core.theme,
                        size: core.selectedSize,
                        isSelected: config.id == selectedID
                    )
                    .onTapGesture {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            selectedID = config.id
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        Button {
                            core.deleteWidget(id: config.id)
                            if selectedID == config.id {
                                selectedID = core.configs.first?.id
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.white.opacity(0.9))
                                .background(Circle().fill(Color.black.opacity(0.5)))
                        }
                        .buttonStyle(.plain)
                        .padding(8)
                    }
                    .onDrag {
                        NSItemProvider(object: config.id.uuidString as NSString)
                    }
                    .onDrop(of: [UTType.text], isTargeted: nil) { providers in
                        guard let provider = providers.first else {
                            return false
                        }
                        provider.loadObject(ofClass: NSString.self) { object, _ in
                            guard let text = object as? String,
                                  let fromID = UUID(uuidString: text) else {
                                return
                            }
                            DispatchQueue.main.async {
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                    core.moveWidget(from: fromID, to: config.id)
                                }
                            }
                        }
                        return true
                    }
                }
            }
        }
    }

    // MARK: 配置编辑面板
    private var editorSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "配置编辑面板", icon: "slider.horizontal.3")

            if let config = selectedConfig {
                let binding = binding(for: config)

                TextField("标题", text: binding.title)
                    .textFieldStyle(.roundedBorder)

                TextField("数值", text: binding.value)
                    .textFieldStyle(.roundedBorder)

                Picker("内容类型", selection: binding.content) {
                    ForEach(WidgetLabContentType.allCases) { type in
                        Text(type.name).tag(type)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("进度 \(Int(binding.progress.wrappedValue * 100))%")
                        .font(.subheadline)
                    Spacer()
                }

                Slider(value: binding.progress, in: 0...1, step: 0.01)

                Button {
                    var updated = config
                    updated.chartPoints = WidgetLabConfig.randomPoints()
                    if let index = core.configs.firstIndex(where: { $0.id == config.id }) {
                        core.configs[index] = updated
                        core.persist()
                    }
                } label: {
                    Label("随机生成图表数据", systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
            } else {
                Text("暂无小组件，请在下方添加一个。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Picker("配色主题", selection: themeBinding) {
                ForEach(WidgetLabTheme.allCases) { theme in
                    Text(theme.name).tag(theme)
                }
            }
            .pickerStyle(.menu)
        }
        .padding(16)
        .background(cardBackground)
    }

    // MARK: 操作区
    private var actionSection: some View {
        HStack(spacing: 12) {
            Button {
                core.addWidget()
                selectedID = core.configs.last?.id
            } label: {
                Label("添加小组件", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button {
                core.reset()
                selectedID = core.configs.first?.id
            } label: {
                Label("恢复默认", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: 导出面板
    private var exportSheet: some View {
        NavigationStack {
            ScrollView {
                Text(exportedText)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("导出配置 JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("复制") {
                        UIPasteboard.general.string = exportedText
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        showExport = false
                    }
                }
            }
        }
    }

    // MARK: 辅助视图与绑定
    private func sectionHeader(title: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(core.theme.accent)
            Text(title)
                .font(.headline)
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20)
            .fill(Color(uiColor: .secondarySystemBackground))
    }

    private var selectedConfig: WidgetLabConfig? {
        guard let id = selectedID else {
            return core.configs.first
        }
        return core.config(withID: id)
    }

    private func binding(for config: WidgetLabConfig) -> Binding<WidgetLabConfig> {
        return Binding(
            get: {
                core.config(withID: config.id) ?? config
            },
            set: { newValue in
                if let index = core.configs.firstIndex(where: { $0.id == config.id }) {
                    core.configs[index] = newValue
                    core.persist()
                }
            }
        )
    }

    private var islandStateBinding: Binding<WidgetLabIslandState> {
        return Binding(
            get: { core.islandState },
            set: { newValue in
                withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                    core.islandState = newValue
                }
                core.persist()
            }
        )
    }

    private var islandTitleBinding: Binding<String> {
        return Binding(
            get: { core.islandTitle },
            set: { newValue in
                core.islandTitle = newValue
                core.persist()
            }
        )
    }

    private var islandMessageBinding: Binding<String> {
        return Binding(
            get: { core.islandMessage },
            set: { newValue in
                core.islandMessage = newValue
                core.persist()
            }
        )
    }

    private var sizeBinding: Binding<WidgetLabSize> {
        return Binding(
            get: { core.selectedSize },
            set: { newValue in
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    core.selectedSize = newValue
                }
                core.persist()
            }
        )
    }

    private var themeBinding: Binding<WidgetLabTheme> {
        return Binding(
            get: { core.theme },
            set: { newValue in
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    core.theme = newValue
                }
                core.persist()
            }
        )
    }
}

// MARK: - 动态岛视图
struct WidgetLabIslandView: View {
    @ObservedObject var core: WidgetLabCore
    @Namespace private var namespace

    private var islandWidth: CGFloat {
        switch core.islandState {
        case .compact: return 190
        case .expanded: return 290
        case .notification: return 320
        }
    }

    private var islandHeight: CGFloat {
        switch core.islandState {
        case .compact: return 44
        case .expanded: return 130
        case .notification: return 74
        }
    }

    private var cornerRadius: CGFloat {
        switch core.islandState {
        case .compact: return 24
        case .expanded: return 34
        case .notification: return 28
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(Color.black)
                .frame(width: islandWidth, height: islandHeight)
                .matchedGeometryEffect(id: "widgetlab.island.background", in: namespace)
                .shadow(color: Color.black.opacity(0.35), radius: 16, y: 8)

            islandContent
                .frame(width: islandWidth - 26, height: islandHeight - 16)
                .matchedGeometryEffect(id: "widgetlab.island.content", in: namespace)
        }
        .frame(height: 150)
        .animation(.spring(response: 0.45, dampingFraction: 0.78), value: core.islandState)
    }

    @ViewBuilder
    private var islandContent: some View {
        switch core.islandState {
        case .compact:
            compactContent
        case .expanded:
            expandedContent
        case .notification:
            notificationContent
        }
    }

    private var compactContent: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 8)
                .fill(core.theme.accentGradient)
                .frame(width: 26, height: 26)
                .overlay(
                    Image(systemName: "waveform")
                        .font(.caption)
                        .foregroundStyle(.white)
                )
            Text(core.islandTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer()
            Image(systemName: "pause.fill")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
        }
    }

    private var expandedContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(core.theme.accentGradient)
                    .frame(width: 44, height: 44)
                    .overlay(
                        Image(systemName: "brain")
                            .foregroundStyle(.white)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(core.islandTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(core.islandMessage)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(2)
                }
                Spacer()
            }
            ProgressView(value: 0.65)
                .tint(core.theme.accent)
        }
    }

    private var notificationContent: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 12)
                .fill(core.theme.accentGradient)
                .frame(width: 44, height: 44)
                .overlay(
                    Image(systemName: "bell.fill")
                        .foregroundStyle(.white)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(core.islandTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(core.islandMessage)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(2)
            }
            Spacer()
        }
    }
}

// MARK: - 小组件预览卡片
struct WidgetLabCardView: View {
    let config: WidgetLabConfig
    let theme: WidgetLabTheme
    let size: WidgetLabSize
    let isSelected: Bool

    private var scale: CGFloat {
        size == .large ? 1.5 : 1.0
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 20)
                .fill(theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(
                            isSelected ? theme.accent : Color.white.opacity(0.12),
                            lineWidth: isSelected ? 2.5 : 1
                        )
                )
                .shadow(
                    color: theme.accent.opacity(isSelected ? 0.45 : 0.18),
                    radius: isSelected ? 18 : 8,
                    y: 6
                )

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: config.content.icon)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.accent)
                    Text(config.content.name)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.accent)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(theme.accent)
                    }
                }

                contentArea

                Spacer(minLength: 0)

                Text(config.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(config.value)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            .padding(14)
        }
        .aspectRatio(size.aspectRatio, contentMode: .fit)
    }

    @ViewBuilder
    private var contentArea: some View {
        switch config.content {
        case .title:
            Text(config.value)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(2)
        case .value:
            Text(config.value)
                .font(.system(size: 32 * scale, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        case .chart:
            WidgetLabBars(points: config.chartPoints, color: theme.accent)
                .frame(height: 60 * scale)
        case .progress:
            HStack(spacing: 10) {
                WidgetLabRing(progress: config.progress, color: theme.accent)
                    .frame(width: 56 * scale, height: 56 * scale)
                Text("\(Int(config.progress * 100))%")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
            }
        }
    }
}

// MARK: - 柱状图
struct WidgetLabBars: View {
    let points: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(points.indices, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color.opacity(0.9))
                        .frame(height: max(0.08, min(1, points[index])) * geometry.size.height)
                }
            }
            .frame(width: geometry.size.width, alignment: .bottom)
        }
    }
}

// MARK: - 环形进度
struct WidgetLabRing: View {
    let progress: Double
    let color: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.22), lineWidth: 7)
            Circle()
                .trim(from: 0, to: CGFloat(max(0, min(1, progress))))
                .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: progress)
        }
    }
}
