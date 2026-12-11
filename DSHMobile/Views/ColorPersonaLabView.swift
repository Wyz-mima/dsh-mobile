import Foundation
import SwiftUI

// MARK: - 主视图：答题 → 画像 → AI 解读

struct ColorPersonaLabView: View {
    @StateObject private var core = ColorPersonaLabCore()
    @State private var showHistory = false

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [.purple.opacity(0.12), .blue.opacity(0.08), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        if let profile = core.result {
                            resultSection(profile: profile)
                        } else {
                            questionSection
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("色彩性格测试")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showHistory = true } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .disabled(core.history.isEmpty)
                }
            }
            .sheet(isPresented: $showHistory) { ColorPersonaHistoryView(core: core, dismiss: { showHistory = false }) }
            .onAppear { core.loadHistoryIfNeeded() }
        }
    }

    @ViewBuilder
    private var questionSection: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                HStack {
                    Text("第 \(core.currentIndex + 1) / \(core.questions.count) 题").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("已选 \(core.answeredCount) 项").font(.caption).foregroundStyle(.secondary)
                }
                ProgressView(value: core.progress).tint(.purple)
            }
            if let q = core.currentQuestion {
                VStack(alignment: .leading, spacing: 8) {
                    Text(q.prompt).font(.title2).fontWeight(.bold)
                    Text(q.detail).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    ForEach(q.options) { opt in
                        Button { core.select(option: opt) } label: {
                            ColorPersonaOptionCard(option: opt, selected: core.isSelected(opt))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 12) {
                    Button("上一题") { core.back() }.buttonStyle(.bordered).disabled(core.currentIndex == 0)
                    Spacer()
                    Button { if core.isLastQuestion { core.finishTest() } else { core.next() } } label: {
                        Text(core.isLastQuestion ? "生成画像" : "下一题").fontWeight(.semibold)
                    }
                    .buttonStyle(.borderedProminent).tint(.purple)
                }
                Text(core.statusMessage).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func resultSection(profile: ColorPersonaProfile) -> some View {
        let dominant = profile.dominant
        VStack(spacing: 18) {
            ColorPersonaRadarView(profile: profile)
            VStack(spacing: 6) {
                Text(ColorPersonaProfile.title(for: dominant)).font(.title).fontWeight(.bold)
                Text(core.statusMessage).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 10) {
                Label("你的色彩构成", systemImage: "chart.bar.fill").font(.headline)
                ForEach(ColorPersonaDimension.allCases) { d in
                    ColorPersonaScoreRow(dimension: d, value: score(d, in: profile))
                }
            }
            .padding(16)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 8) {
                Label("性格解读", systemImage: "text.book.closed.fill").font(.headline)
                if core.isLoadingAI {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("AI 正在生成深度解读…").font(.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    Text(core.aiText).font(.body).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
            HStack(spacing: 12) {
                Button("重新测试") { core.resetTest() }.buttonStyle(.bordered)
                Button("查看历史") { showHistory = true }.buttonStyle(.borderedProminent).tint(.purple)
                    .disabled(core.history.isEmpty)
            }
        }
    }

    private func score(_ d: ColorPersonaDimension, in p: ColorPersonaProfile) -> Double {
        switch d {
        case .red: return p.red
        case .yellow: return p.yellow
        case .blue: return p.blue
        case .green: return p.green
        }
    }
}

// MARK: - 色卡

private struct ColorPersonaOptionCard: View {
    let option: ColorPersonaOption
    let selected: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 18)
                .fill(LinearGradient(
                    colors: [option.swatchColor.opacity(0.95), option.swatchColor.opacity(0.55)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: option.symbol).font(.title2).foregroundStyle(.white)
                Spacer(minLength: 6)
                Text(option.label).font(.subheadline).fontWeight(.semibold).foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.8)
            }
            .padding(14)
            if selected {
                RoundedRectangle(cornerRadius: 18).stroke(.white, lineWidth: 3)
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(8)
            }
        }
        .frame(height: 118)
        .shadow(color: option.swatchColor.opacity(selected ? 0.45 : 0.18), radius: selected ? 10 : 4, y: 3)
        .scaleEffect(selected ? 1.02 : 1.0)
        .animation(.easeInOut(duration: 0.15), value: selected)
    }
}

// MARK: - 得分条

private struct ColorPersonaScoreRow: View {
    let dimension: ColorPersonaDimension
    let value: Double

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(dimension.rawValue + " · " + title).font(.caption)
                Spacer()
                Text(String(format: "%.0f", value)).font(.caption).foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(dimension.tint.opacity(0.15))
                    Capsule().fill(dimension.tint.gradient)
                        .frame(width: geo.size.width * CGFloat(min(100, max(0, value))) / 100)
                }
            }
            .frame(height: 8)
        }
    }

    private var title: String {
        switch dimension {
        case .red: return "行动力"
        case .yellow: return "社交力"
        case .blue: return "思考力"
        case .green: return "共情力"
        }
    }
}

// MARK: - 雷达图：Canvas 只画路径/圆点，所有文字用 SwiftUI Text 叠加

private struct ColorPersonaRadarView: View {
    let profile: ColorPersonaProfile

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let cx = w / 2, cy = h / 2
            let radius = max(10, min(w, h) / 2 - 34)
            ZStack {
                Canvas { context, size in
                    let ccx = size.width / 2, ccy = size.height / 2
                    let r = max(10, min(size.width, size.height) / 2 - 34)
                    let dirs: [CGPoint] = [CGPoint(x: 0, y: -1), CGPoint(x: 1, y: 0),
                                           CGPoint(x: 0, y: 1), CGPoint(x: -1, y: 0)]
                    func point(_ i: Int, _ ratio: CGFloat) -> CGPoint {
                        CGPoint(x: ccx + dirs[i].x * r * ratio, y: ccy + dirs[i].y * r * ratio)
                    }
                    for level in [CGFloat(0.25), 0.5, 0.75, 1.0] {
                        var path = Path()
                        for i in 0..<4 {
                            let p = point(i, level)
                            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                        }
                        path.closeSubpath()
                        context.stroke(path, with: .color(.gray.opacity(0.35)), lineWidth: 1)
                    }
                    for i in 0..<4 {
                        var axis = Path()
                        axis.move(to: CGPoint(x: ccx, y: ccy))
                        axis.addLine(to: point(i, 1.0))
                        context.stroke(axis, with: .color(.gray.opacity(0.25)), lineWidth: 1)
                    }
                    let scores = profile.values.map { CGFloat(min(100, max(0, $0)) / 100) }
                    var dataPath = Path()
                    for i in 0..<4 {
                        let p = point(i, scores[i])
                        if i == 0 { dataPath.move(to: p) } else { dataPath.addLine(to: p) }
                    }
                    dataPath.closeSubpath()
                    let gradient = Gradient(colors: [.purple.opacity(0.60), .blue.opacity(0.35)])
                    context.fill(dataPath, with: .linearGradient(
                        gradient, startPoint: CGPoint(x: ccx, y: ccy - r),
                        endPoint: CGPoint(x: ccx, y: ccy + r)))
                    context.stroke(dataPath, with: .color(.purple), lineWidth: 2)
                    let tints: [Color] = [.red, .yellow, .blue, .green]
                    for i in 0..<4 {
                        let p = point(i, scores[i])
                        let dot = Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
                        context.fill(dot, with: .color(tints[i]))
                    }
                }
                .frame(width: w, height: h)
                ColorPersonaRadarLabel(title: "红 · 行动", value: profile.red, tint: .red).position(x: cx, y: max(16, cy - radius - 22))
                ColorPersonaRadarLabel(title: "黄 · 社交", value: profile.yellow, tint: .yellow).position(x: min(w - 44, cx + radius + 40), y: cy)
                ColorPersonaRadarLabel(title: "蓝 · 思考", value: profile.blue, tint: .blue).position(x: cx, y: min(h - 16, cy + radius + 22))
                ColorPersonaRadarLabel(title: "绿 · 共情", value: profile.green, tint: .green).position(x: max(44, cx - radius - 40), y: cy)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 340)
    }
}

private struct ColorPersonaRadarLabel: View {
    let title: String
    let value: Double
    let tint: Color

    var body: some View {
        VStack(spacing: 2) {
            Circle().fill(tint).frame(width: 8, height: 8)
            Text(title).font(.caption2).fontWeight(.semibold)
            Text(String(format: "%.0f", value)).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(width: 88)
    }
}

// MARK: - 历史画像

private struct ColorPersonaHistoryView: View {
    @ObservedObject var core: ColorPersonaLabCore
    let dismiss: () -> Void

    var body: some View {
        NavigationStack {
            List {
                if core.history.isEmpty {
                    ContentUnavailableView("还没有记录", systemImage: "clock",
                                           description: Text("完成一次测试后，画像会保存在这里。"))
                } else {
                    ForEach(core.history) { entry in
                        Button {
                            core.show(entry: entry)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 8).fill(entry.dominant.tint.gradient)
                                    .frame(width: 6, height: 44)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(ColorPersonaProfile.title(for: entry.dominant))
                                        .font(.subheadline).fontWeight(.semibold)
                                    Text(entry.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Section {
                        Button("清空全部历史", role: .destructive) { core.clearHistory() }
                    }
                }
            }
            .navigationTitle("历史画像")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
    }
}
