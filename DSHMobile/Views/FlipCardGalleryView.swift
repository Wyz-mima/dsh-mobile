import SwiftUI
import UIKit
import CoreGraphics

// MARK: - 单张可翻转卡片（正面封面 / 背面详情）

struct FlipCardGalleryCardView: View {
    let card: FlipCardGalleryCard
    let flipped: Bool
    let axis: FlipCardGalleryAxis
    let perspective: Double
    let duration: Double
    let corner: Double
    var detail: Bool = false

    var body: some View {
        ZStack {
            frontView
                .opacity(flipped ? 0 : 1)
            backView
                // 先把背面预先镜像，父层再翻 180° 后文字才是正的
                .rotation3DEffect(.degrees(180), axis: axis.axis)
                .opacity(flipped ? 1 : 0)
        }
        .rotation3DEffect(
            .degrees(flipped ? 180 : 0),
            axis: axis.axis,
            anchor: .center,
            anchorZ: 0,
            perspective: CGFloat(perspective)
        )
        .animation(.easeInOut(duration: duration), value: flipped)
        .clipShape(RoundedRectangle(cornerRadius: corner))
    }

    private var frontView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: card.symbol)
                    .font(detail ? .largeTitle : .title2)
                    .foregroundStyle(.white)
                Spacer()
                if card.isFavorite {
                    Image(systemName: "star.fill")
                        .font(.caption)
                        .foregroundStyle(.yellow)
                }
            }
            Spacer(minLength: 0)
            Text(card.title)
                .font(detail ? .title : .headline)
                .foregroundStyle(.white)
            Text(card.subtitle).font(detail ? .subheadline : .caption).foregroundStyle(.white.opacity(0.8))
            Text(card.frontText)
                .font(detail ? .body : .footnote)
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(detail ? 4 : 2)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(FlipCardGalleryCore.color(hex: card.hex))
    }

    private var backView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("详情 / DETAIL")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white.opacity(0.8))
            Text(card.title)
                .font(detail ? .title2 : .headline)
                .foregroundStyle(.white)
            Text(card.backText)
                .font(detail ? .body : .footnote)
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(detail ? 8 : 4)
            Spacer(minLength: 0)
            HStack {
                Image(systemName: card.symbol)
                Text(card.subtitle)
            }
            .font(.caption)
            .foregroundStyle(.white.opacity(0.75))
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(FlipCardGalleryCore.color(hex: card.hex).opacity(0.82))
    }
}

// MARK: - 画廊主视图

struct FlipCardGalleryView: View {
    @StateObject private var store = FlipCardGalleryStore()
    @Namespace private var namespace
    @State private var showingAdd = false
    @State private var selectedID: UUID?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                controlPanel
                cardGrid
            }
            .navigationTitle("翻转卡片画廊")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $store.query, prompt: "搜索标题或文案")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingAdd = true } label: { Image(systemName: "plus.circle.fill") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { store.randomFlip(); impact(.light) } label: {
                            Label("随机翻牌", systemImage: "shuffle")
                        }
                        Button { store.flipAll(); impact(.heavy) } label: {
                            Label("全部翻面", systemImage: "rectangle.on.rectangle")
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $showingAdd) {
                FlipCardGalleryAddView(store: store)
            }
        }
        .overlay { detailOverlay }
    }

    // MARK: 控制面板

    private var controlPanel: some View {
        VStack(spacing: 10) {
            settingRow("翻转方向") {
                Picker("", selection: Binding(
                    get: { self.store.axis },
                    set: { self.store.axis = $0; self.store.save(); self.selectionFeedback() }
                )) {
                    ForEach(FlipCardGalleryAxis.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            sliderRow("透视强度", binding: doubleBinding(\.perspective), in: 0.2...1.0)
            sliderRow("翻转时长", binding: doubleBinding(\.duration), in: 0.15...1.5)
            settingRow("布局列数") {
                Picker("", selection: Binding(
                    get: { self.store.columns },
                    set: { self.store.columns = $0; self.store.save() }
                )) {
                    ForEach([2, 3, 4], id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
            }
            sliderRow("圆角", binding: doubleBinding(\.corner), in: 0...40)
            sliderRow("间隙", binding: doubleBinding(\.spacing), in: 4...32)
            sliderRow("阴影", binding: doubleBinding(\.shadow), in: 0...30)
            HStack(spacing: 10) {
                Button { store.randomFlip(); impact(.light) } label: {
                    Label("随机翻牌", systemImage: "shuffle")
                }
                Button { store.flipAll(); impact(.heavy) } label: {
                    Label("全部翻面", systemImage: "rectangle.on.rectangle")
                }
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.bordered)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }

    private func settingRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.subheadline).frame(width: 68, alignment: .leading)
            content()
        }
    }

    private func sliderRow(_ title: String, binding: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        settingRow(title) { Slider(value: binding, in: range) }
    }

    private func doubleBinding(_ keyPath: WritableKeyPath<FlipCardGalleryStore, Double>) -> Binding<Double> {
        Binding(get: { self.store[keyPath: keyPath] }, set: { value in
            self.store.objectWillChange.send()
            self.saveViaKeyPath(keyPath, value: value)
        })
    }

    private func saveViaKeyPath(_ keyPath: WritableKeyPath<FlipCardGalleryStore, Double>, value: Double) {
        var s = self.store
        s[keyPath: keyPath] = value
        s.save()
    }

    // MARK: 网格

    private var gridItems: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: store.spacing), count: store.columns)
    }

    private var cardGrid: some View {
        ScrollView {
            LazyVGrid(columns: gridItems, spacing: store.spacing) {
                ForEach(store.visibleCards) { card in
                    gridCard(card)
                }
            }
            .padding()
        }
    }

    private func gridCard(_ card: FlipCardGalleryCard) -> some View {
        FlipCardGalleryCardView(card: card, flipped: store.isFlipped(card.id),
                                axis: store.axis, perspective: store.perspective,
                                duration: store.duration, corner: store.corner)
        .frame(height: 150)
        .overlay(alignment: .bottomTrailing) {
            Button {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                    selectedID = card.id
                }
                selectionFeedback()
            } label: {
                Image(systemName: "viewfinder")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .padding(8)
        }
        .shadow(radius: store.shadow)
        .contentShape(RoundedRectangle(cornerRadius: store.corner))
        .onTapGesture {
            withAnimation {
                store.toggleFlip(card.id)
                impact(.medium)
            }
        }
        .matchedGeometryEffect(id: card.id, in: namespace, isSource: selectedID == nil)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                store.deleteCard(card.id)
                impact(.heavy)
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                store.toggleFavorite(card.id)
                selectionFeedback()
            } label: {
                Label(card.isFavorite ? "取消收藏" : "置顶", systemImage: "star.fill")
            }
            .tint(.orange)
        }
    }

    // MARK: 翻牌对齐（matchedGeometryEffect）详情层

    @ViewBuilder
    private var detailOverlay: some View {
        if let id = selectedID,
           let card = store.cards.first(where: { $0.id == id }) {
            ZStack {
                Color.black.opacity(0.5)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                            selectedID = nil
                        }
                    }

                VStack(spacing: 18) {
                    FlipCardGalleryCardView(card: card, flipped: store.isFlipped(card.id),
                                            axis: store.axis, perspective: store.perspective,
                                            duration: store.duration, corner: store.corner, detail: true)
                    .frame(width: 280, height: 380)
                    .shadow(radius: 24)
                    .matchedGeometryEffect(id: card.id, in: namespace, isSource: true)
                    .onTapGesture {
                        withAnimation {
                            store.toggleFlip(card.id)
                            impact(.medium)
                        }
                    }

                    HStack(spacing: 14) {
                        Button("翻面") {
                            withAnimation {
                                store.toggleFlip(card.id)
                                impact(.medium)
                            }
                        }
                        Button("关闭") {
                            withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                                selectedID = nil
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    // MARK: 触感反馈（UIKit 标准 API）

    private func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }

    private func selectionFeedback() {
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
    }
}

// MARK: - 新增卡片表单

struct FlipCardGalleryAddView: View {
    @ObservedObject var store: FlipCardGalleryStore
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var subtitle = ""
    @State private var frontText = ""
    @State private var backText = ""
    @State private var symbol = "sparkles"
    @State private var hex = FlipCardGalleryCore.palette[0]
    @State private var isFavorite = false

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("标题", text: $title)
                    TextField("副标题", text: $subtitle)
                }
                Section("正反面文案") {
                    TextField("正面文案", text: $frontText)
                    TextField("背面详情", text: $backText)
                }
                Section("外观") {
                    TextField("SF Symbol 名称", text: $symbol)
                    HStack(spacing: 6) {
                        Image(systemName: symbol.isEmpty ? "sparkles" : symbol)
                            .font(.title2)
                            .foregroundStyle(FlipCardGalleryCore.color(hex: hex))
                        Text("图标预览")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 38))], spacing: 12) {
                        ForEach(FlipCardGalleryCore.palette, id: \.self) { item in
                            Button {
                                hex = item
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(FlipCardGalleryCore.color(hex: item))
                                    if hex == item {
                                        Circle()
                                            .stroke(.white, lineWidth: 3)
                                            .padding(2)
                                    }
                                }
                                .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Toggle("收藏并置顶", isOn: $isFavorite)
                }
            }
            .navigationTitle("新增卡片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let card = FlipCardGalleryCard(
                            title: title.isEmpty ? "未命名卡片" : title, subtitle: subtitle,
                            frontText: frontText, backText: backText, hex: hex,
                            symbol: symbol.isEmpty ? "sparkles" : symbol, isFavorite: isFavorite
                        )
                        store.addCard(card)
                        dismiss()
                    }
                    .disabled(title.isEmpty)
                }
            }
        }
    }
}
