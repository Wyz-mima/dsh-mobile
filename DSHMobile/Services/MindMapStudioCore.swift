import Foundation
import SwiftUI

// MARK: - 数据模型

/// 导图节点：根节点与子节点共用同一模型，支持折叠与递归编解码。
struct MindMapNode: Identifiable, Codable {
    var id: UUID
    var text: String
    var children: [MindMapNode]
    var isCollapsed: Bool

    init(id: UUID = UUID(),
         text: String = "",
         children: [MindMapNode] = [],
         isCollapsed: Bool = false) {
        self.id = id
        self.text = text
        self.children = children
        self.isCollapsed = isCollapsed
    }
}

/// 视图模式：大纲缩进列表 / 图形连线画布。
enum MindMapViewMode: Int, Codable {
    case outline = 0
    case graph = 1
}

/// 归档到 UserDefaults 的整份导图文档。
struct MindMapDocument: Codable {
    var title: String
    var root: MindMapNode
    var viewMode: MindMapViewMode
    var scale: Double
}

// MARK: - 状态管理

/// 手脑图编辑器核心：节点增删改、折叠展开、布局数据、导出与本地持久化。
class MindMapStudioCore: ObservableObject {
    @Published var title: String = "我的思维导图"
    @Published var root: MindMapNode = MindMapNode(text: "中心主题")
    @Published var selectedNodeID: UUID? = nil
    @Published var viewMode: MindMapViewMode = .outline
    @Published var scale: CGFloat = 1.0

    private let storageKey = "MindMapStudio.Document.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let document = try? JSONDecoder().decode(MindMapDocument.self, from: data) {
            self.title = document.title
            self.root = document.root
            self.viewMode = document.viewMode
            self.scale = CGFloat(document.scale)
        }
        self.selectedNodeID = self.root.id
    }

    // MARK: 本地持久化

    /// 将当前导图写入 UserDefaults。
    func save() {
        let document = MindMapDocument(title: title, root: root, viewMode: viewMode, scale: Double(scale))
        if let data = try? JSONEncoder().encode(document) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    /// 重置为一张空白导图。
    func resetDocument() {
        title = "我的思维导图"
        root = MindMapNode(text: "中心主题")
        selectedNodeID = root.id
        scale = 1.0
        save()
    }

    // MARK: 查询

    /// 按标识查找节点（递归，返回当前树中的最新值）。
    func node(withID id: UUID) -> MindMapNode? {
        func search(_ node: MindMapNode) -> MindMapNode? {
            if node.id == id { return node }
            for child in node.children {
                if let found = search(child) { return found }
            }
            return nil
        }
        return search(root)
    }

    /// 统计全部节点数量。
    func nodeCount() -> Int {
        func count(_ node: MindMapNode) -> Int {
            return 1 + node.children.reduce(0) { total, child in total + count(child) }
        }
        return count(root)
    }

    // MARK: 增删改

    /// 修改节点文本。
    func updateText(id: UUID, text: String) {
        mutate(id, in: &root) { node in
            node.text = text
        }
        save()
    }

    /// 展开或折叠指定节点的子节点。
    func toggleCollapse(id: UUID) {
        mutate(id, in: &root) { node in
            if !node.children.isEmpty {
                node.isCollapsed.toggle()
            }
        }
        save()
    }

    /// 批量展开或折叠整棵树。
    func setAllCollapsed(_ collapsed: Bool) {
        func apply(to node: inout MindMapNode) {
            if !node.children.isEmpty {
                node.isCollapsed = collapsed
            }
            for index in node.children.indices {
                apply(to: &node.children[index])
            }
        }
        apply(to: &root)
        save()
    }

    /// 在指定节点下新增子节点。
    func addChild(to parentID: UUID) {
        let child = MindMapNode(text: "新节点")
        mutate(parentID, in: &root) { node in
            node.children.append(child)
            node.isCollapsed = false
        }
        selectedNodeID = child.id
        save()
    }

    /// 删除指定节点及其整棵子树；根节点不可删除。
    func deleteNode(id: UUID) {
        guard id != root.id else { return }

        func remove(from node: inout MindMapNode) {
            node.children.removeAll { $0.id == id }
            for index in node.children.indices {
                remove(from: &node.children[index])
            }
        }
        remove(from: &root)
        if selectedNodeID == id {
            selectedNodeID = root.id
        }
        save()
    }

    /// 递归定位并修改节点。
    private func mutate(_ id: UUID,
                        in node: inout MindMapNode,
                        _ block: (inout MindMapNode) -> Void) {
        if node.id == id {
            block(&node)
            return
        }
        for index in node.children.indices {
            mutate(id, in: &node.children[index], block)
        }
    }

    // MARK: 导出

    /// 导出为缩进文本：每层两个空格。
    func exportIndentedText() -> String {
        var lines: [String] = []
        func walk(_ node: MindMapNode, level: Int) {
            let indent = String(repeating: "  ", count: level)
            lines.append(indent + node.text)
            for child in node.children {
                walk(child, level: level + 1)
            }
        }
        walk(root, level: 0)
        return lines.joined(separator: "\n")
    }

    /// 导出为格式化 JSON 文本。
    func exportJSON() -> String {
        let document = MindMapDocument(title: title, root: root, viewMode: viewMode, scale: Double(scale))
        guard let data = try? JSONEncoder().encode(document),
              let string = String(data: data, encoding: .utf8) else {
            return ""
        }
        return string
    }
}
