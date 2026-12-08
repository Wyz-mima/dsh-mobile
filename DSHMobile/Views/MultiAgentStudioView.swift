//
//  MultiAgentStudioView.swift
//  DSHMobile · 多 Agent 协作编排（界面层）
//  仅 SwiftUI + Foundation；iOS 17+；不使用 iOS 26 API。入口：MultiAgentStudioView。
//
import SwiftUI

extension MultiAgentTone {
    var color: Color {
        switch self {
        case .blue: return .blue
        case .violet: return .purple
        case .green: return .green
        case .orange: return .orange
        case .rose: return .pink
        case .teal: return .teal
        }
    }
}

struct MultiAgentStudioView: View {
    @StateObject private var engine: MultiAgentStudioEngine
    @State private var editingRole: MultiAgentRole?

    init(aiHandler: @escaping MultiAgentAIHandler = multiAgentLocalTemplate) {
        _engine = StateObject(wrappedValue: MultiAgentStudioEngine(aiHandler: aiHandler))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerCard
                    goalCard
                    strategyCard
                    rolesCard
                    timelineCard
                }.padding(16)
            }
            .background(Color.secondary.opacity(0.06))
            .navigationTitle("多 Agent 协作")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $editingRole) { role in
                MultiAgentRoleEditor(role: role) { updated in
                    if let index = engine.roles.firstIndex(where: { $0.id == updated.id }) {
                        engine.roles[index] = updated
                    }
                }
            }
        }
    }

    // MARK: - 顶部说明
    private var headerCard: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(LinearGradient(colors: [Color.blue.opacity(0.28), Color.purple.opacity(0.28)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "person.3.fill").font(.title2)
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text("协作编排工作台").font(.headline)
                Text("分工 · 辩论 · 投票 · 综合，让多个 Agent 围绕一个目标协作")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 目标输入
    private var goalCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("目标", systemImage: "target").font(.subheadline.weight(.semibold))
            TextField("例如：为一款笔记 App 设计冷启动方案", text: $engine.goal, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(3)
            HStack(spacing: 8) {
                if engine.isRunning {
                    ProgressView().controlSize(.small)
                    Text("第 \(engine.round) 轮协作中…").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { Task { await engine.start() } } label: {
                    Label(engine.isRunning ? "协作中" : "开始协作", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent).controlSize(.small)
                .disabled(engine.isRunning || engine.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !engine.errorMessage.isEmpty {
                Text(engine.errorMessage).font(.caption).foregroundStyle(.red)
            }
        }.padding(14).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 策略分段控件
    private var strategyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("协作策略", systemImage: "slider.horizontal.3").font(.subheadline.weight(.semibold))
            Picker("策略", selection: $engine.strategy) {
                ForEach(MultiAgentStrategy.allCases, id: \.self) { item in Text(item.label).tag(item) }
            }.pickerStyle(.segmented)
            Text(engine.strategy.hint).font(.caption).foregroundStyle(.secondary)
        }.padding(14).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 角色卡片
    private var rolesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Agent 角色", systemImage: "person.crop.circle.badge.plus")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("恢复默认") { engine.resetRoles() }
                    .font(.caption).buttonStyle(.plain).foregroundStyle(.blue)
            }
            ForEach(engine.roles) { role in roleCard(role) }
        }.padding(14).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func roleCard(_ role: MultiAgentRole) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(role.tone.color.opacity(0.16))
                Image(systemName: role.icon).font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(role.tone.color)
            }.frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(role.name).font(.subheadline.weight(.semibold))
                    Text(role.kind.label).font(.caption2).foregroundStyle(.secondary)
                }
                Text(role.systemPrompt).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            Toggle("", isOn: enabledBinding(for: role.id)).labelsHidden().tint(role.tone.color)
            Button { editingRole = role } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 14, weight: .semibold))
            }.buttonStyle(.plain).foregroundStyle(.blue)
        }
        .padding(10)
        .background(role.tone.color.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        .opacity(role.isEnabled ? 1 : 0.5)
    }

    private func enabledBinding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { engine.roles.first { $0.id == id }?.isEnabled ?? false },
            set: { newValue in
                if let index = engine.roles.firstIndex(where: { $0.id == id }) {
                    engine.roles[index].isEnabled = newValue
                }
            }
        )
    }

    // MARK: - 发言时间线
    private var timelineCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("协作时间线", systemImage: "bubble.left.and.bubble.right")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(engine.utterances.count) 条发言").font(.caption).foregroundStyle(.secondary)
                if !engine.utterances.isEmpty {
                    Button("清空") { engine.clearTranscript() }
                        .font(.caption).buttonStyle(.plain).foregroundStyle(.blue)
                }
            }
            if engine.utterances.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right").foregroundStyle(.secondary)
                    Text("设置目标并开始协作后，发言会实时出现在这里。")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(.vertical, 6)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(engine.utterances) { utterance in utteranceRow(utterance) }
                }.animation(.easeInOut(duration: 0.2), value: engine.utterances.count)
            }
            if !engine.finalSummary.isEmpty { summaryBlock }
        }.padding(14).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func utteranceRow(_ utterance: MultiAgentUtterance) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 0) {
                Image(systemName: utterance.icon).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(utterance.tone.color)
                Rectangle().fill(Color.secondary.opacity(0.22)).frame(width: 1.5).frame(maxHeight: .infinity)
            }.frame(width: 26)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(utterance.roleName).font(.caption.weight(.semibold))
                        .foregroundStyle(utterance.tone.color)
                    Text(utterance.kind.label).font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text(utterance.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text(utterance.text).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(utterance.tone.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .padding(.bottom, 8)
        }.transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var summaryBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("最终综合", systemImage: "sparkles").font(.subheadline.weight(.semibold))
            Text(engine.finalSummary).font(.caption).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }.padding(12).background(
            LinearGradient(colors: [Color.purple.opacity(0.14), Color.blue.opacity(0.10)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - 角色编辑器（sheet(item:) 传入 Identifiable 的 MultiAgentRole）

struct MultiAgentRoleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MultiAgentRole
    private var onSave: (MultiAgentRole) -> Void

    init(role: MultiAgentRole, onSave: @escaping (MultiAgentRole) -> Void) {
        _draft = State(initialValue: role)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("角色信息") {
                    TextField("名称", text: $draft.name)
                    Picker("预设类型", selection: $draft.kind) {
                        ForEach(MultiAgentRoleKind.allCases, id: \.self) { kind in Text(kind.label).tag(kind) }
                    }
                    TextField("图标名（SF Symbol）", text: $draft.icon)
                }
                Section("系统提示") {
                    TextEditor(text: $draft.systemPrompt).frame(minHeight: 100)
                }
                Section("外观与状态") {
                    Picker("颜色", selection: $draft.tone) {
                        ForEach(MultiAgentTone.allCases, id: \.self) { tone in
                            HStack(spacing: 8) {
                                Circle().fill(tone.color).frame(width: 12, height: 12)
                                Text(tone.label)
                            }.tag(tone)
                        }
                    }
                    Toggle("启用该角色", isOn: $draft.isEnabled)
                }
            }
            .navigationTitle("编辑 Agent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { onSave(draft); dismiss() }
                }
            }
        }
    }
}

struct MultiAgentStudioView_Previews: PreviewProvider {
    static var previews: some View { MultiAgentStudioView() }
}
