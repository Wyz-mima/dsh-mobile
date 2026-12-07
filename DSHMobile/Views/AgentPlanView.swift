//
//  AgentPlanView.swift
//  DSHMobile · Agent 计划模式可视化视图
//
//  仅依赖 SwiftUI + AgentPlanner.swift。Swift 5.9 / iOS 17+，无第三方 SPM，无 iOS 26 专属 API。
//  功能：目标输入、步骤时间线、状态图标、展开结果、失败步「重试本步」、总进度环、实时状态条。
//  默认用 .shared 实例与注入闭包；也可传 onRequestPlan / onConfirm 自定义行为。
//

import SwiftUI

struct AgentPlanView: View {
    @ObservedObject var store: AgentPlanStore
    @ObservedObject var planner: AgentPlanner

    /// 可选：自定义「生成计划」；nil 时直接调用 planner.generatePlan
    var onRequestPlan: ((String) -> Void)?
    /// 可选：自定义「确认执行」；nil 时直接调用 planner.run
    var onConfirm: ((AgentPlan) -> Void)?

    @State private var goal = ""
    @State private var expanded: Set<UUID> = []

    init(
        store: AgentPlanStore = .shared,
        planner: AgentPlanner = .shared,
        onRequestPlan: ((String) -> Void)? = nil,
        onConfirm: ((AgentPlan) -> Void)? = nil
    ) {
        self.store = store
        self.planner = planner
        self.onRequestPlan = onRequestPlan
        self.onConfirm = onConfirm
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            inputBar
            if let plan = displayedPlan {
                planCard(plan)
            } else {
                emptyView
            }
        }
    }

    private var displayedPlan: AgentPlan? {
        store.activePlan ?? store.plans.first
    }

    // MARK: - 目标输入 / 实时状态条

    private var inputBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("描述复杂目标，AI 将拆解为步骤…", text: $goal)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.go)
                    .onSubmit { submitGoal() }
                Button(action: submitGoal) {
                    Image(systemName: "wand.and.stars")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || planner.isRunning)
            }

            if planner.isRunning {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(planner.statusText.isEmpty ? "正在编排执行…" : planner.statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button("停止") {
                        if let plan = displayedPlan { planner.cancelPlan(plan.id) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private func submitGoal() {
        let g = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !g.isEmpty, !planner.isRunning else { return }
        goal = ""
        if let onRequestPlan = onRequestPlan {
            onRequestPlan(g)
        } else {
            let p = planner   // 只捕获服务引用，避免闭包持有整个 View
            Task { await p.generatePlan(goal: g) }
        }
    }

    // MARK: - 空状态

    private var emptyView: some View {
        HStack(spacing: 10) {
            Image(systemName: "checklist")
                .font(.title3)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("还没有任务计划")
                    .font(.subheadline.weight(.semibold))
                Text("输入上方目标，AI 会拆解成可逐步执行的计划")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - 计划卡片

    private func planCard(_ plan: AgentPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(plan.goal)
                    .font(.headline)
                    .lineLimit(2)
                Spacer()
                statusPill(plan.status)
            }

            if !plan.summary.isEmpty {
                Text(plan.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            progressHeader(plan)

            HStack {
                Text("创建于 \(plan.createdAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                actions(for: plan)
            }

            Divider()
            timeline(plan)
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    /// 总进度环（自绘 Shape，避免依赖 iOS 16+ Gauge）
    private func progressHeader(_ plan: AgentPlan) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("总进度")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("\(plan.completedCount)/\(plan.steps.count) 步已完成")
                    .font(.subheadline.weight(.semibold))
                if !planner.statusText.isEmpty {
                    Text(planner.statusText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            AgentProgressRing(progress: plan.progress, tint: statusColor(plan.status))
                .frame(width: 58, height: 58)
        }
    }

    @ViewBuilder
    private func actions(for plan: AgentPlan) -> some View {
        switch plan.status {
        case .draft:
            Button("确认并执行") { confirm(plan) }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            Button("放弃") { planner.cancelPlan(plan.id) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        case .active:
            Button("停止") { planner.cancelPlan(plan.id) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        default:
            Button("重新执行") { confirm(plan) }
                .controlSize(.small)
            Button(role: .destructive) { store.delete(plan.id) } label: {
                Image(systemName: "trash")
            }
            .controlSize(.small)
        }
    }

    private func statusPill(_ status: PlanStatus) -> some View {
        Text(status.label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(statusColor(status).opacity(0.15), in: Capsule())
            .foregroundStyle(statusColor(status))
    }

    // MARK: - 步骤时间线

    private func timeline(_ plan: AgentPlan) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(plan.steps.indices, id: \.self) { index in
                stepRow(plan.steps[index], index: index, in: plan)
            }
        }
    }

    private func stepRow(_ step: PlanStep, index: Int, in plan: AgentPlan) -> some View {
        HStack(alignment: .top, spacing: 10) {
            stepAxis(step, isLast: index == plan.steps.count - 1)

            VStack(alignment: .leading, spacing: 4) {
                Button { toggleExpand(step.id) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(step.title)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Spacer()
                        if step.attempts > 1 {
                            Text("×\(step.attempts)")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        Text(step.status.label)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if expanded.contains(step.id) {
                    detailBlock(step)
                }

                HStack(spacing: 12) {
                    Button { toggleExpand(step.id) } label: {
                        Image(systemName: expanded.contains(step.id) ? "chevron.up" : "chevron.down")
                    }
                    .buttonStyle(.plain)

                    // 失败步骤的「重试本步」按钮
                    if step.status == .failed {
                        Button { retry(step, in: plan) } label: {
                            Label("重试本步", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(planner.isRunning)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(step.id == plan.currentStepID ? Color.accentColor.opacity(0.10) : Color.clear)
        )
    }

    private func stepAxis(_ step: PlanStep, isLast: Bool) -> some View {
        VStack(spacing: 0) {
            Image(systemName: step.status.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(stepColor(step.status))
            if !isLast {
                Rectangle()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(width: 22)
    }

    @ViewBuilder
    private func detailBlock(_ step: PlanStep) -> some View {
        if !step.detail.isEmpty {
            Text(step.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if !step.result.isEmpty {
            Text(step.result)
                .font(.caption)
                .textSelection(.enabled)
        }
        if !step.error.isEmpty {
            Text("失败原因：\(step.error)")
                .font(.caption)
                .foregroundStyle(.red)
        }
    }

    // MARK: - 交互

    private func toggleExpand(_ id: UUID) {
        if expanded.contains(id) {
            expanded.remove(id)
        } else {
            expanded.insert(id)
        }
    }

    private func confirm(_ plan: AgentPlan) {
        if let onConfirm = onConfirm {
            onConfirm(plan)
        } else {
            let p = planner
            let id = plan.id
            Task { await p.run(planID: id) }
        }
    }

    private func retry(_ step: PlanStep, in plan: AgentPlan) {
        let p = planner
        let sid = step.id
        let pid = plan.id
        Task { await p.retryStep(stepID: sid, in: pid) }
    }

    // MARK: - 配色（语义色，不依赖项目主题）

    private func statusColor(_ status: PlanStatus) -> Color {
        switch status {
        case .draft: return .orange
        case .active: return .accentColor
        case .completed: return .green
        case .failed: return .red
        case .cancelled: return .secondary
        }
    }

    private func stepColor(_ status: StepStatus) -> Color {
        switch status {
        case .pending: return .secondary
        case .running: return .accentColor
        case .done: return .green
        case .failed: return .red
        }
    }
}

// MARK: - 自绘进度环

private struct AgentProgressRing: View {
    var progress: Double
    var tint: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.18), lineWidth: 7)
            AgentRingShape(progress: progress)
                .stroke(tint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
            Text("\(Int((progress * 100).rounded()))%")
                .font(.caption2.weight(.bold))
                .foregroundStyle(tint)
        }
        .animation(.easeInOut(duration: 0.25), value: progress)
    }
}

private struct AgentRingShape: Shape {
    var progress: Double

    /// 让进度变化可被 SwiftUI 插值动画
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let clamped = min(max(progress, 0), 1)
        guard clamped > 0 else { return path }
        let lineWidth: CGFloat = 7
        let radius = max(0, (min(rect.width, rect.height) - lineWidth) / 2)
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: radius,
            startAngle: .degrees(-90),
            endAngle: .degrees(-90 + 360 * clamped),
            clockwise: false
        )
        return path
    }
}

// MARK: - 预览

struct AgentPlanView_Previews: PreviewProvider {
    static var previews: some View {
        AgentPlanView()
            .padding()
    }
}
