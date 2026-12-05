import SwiftUI

struct SessionsView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List {
                ForEach(vm.sessions) { s in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(s.title).font(.headline)
                            Text("\(s.messages.count) 条消息" + (s.id == vm.currentID ? " · 当前" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("打开") { vm.currentID = s.id; dismiss() }.buttonStyle(.borderless)
                    }
                }
                .onDelete { idx in
                    if let i = idx.first { vm.deleteSession(vm.sessions[i]) }
                }
                Section { Button("新建会话") { vm.newSession(); dismiss() } }
            }
            .navigationTitle("会话").toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
    }
}
