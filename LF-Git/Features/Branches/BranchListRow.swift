/// One visible row of the branch list: a branch, or a folder (or remote) that opens and closes.
///
/// The tree is shown as one flat run of rows, not nested `DisclosureGroup`s: with those, clicking a branch far down
/// the list made the outline view lose its place and jump to the top.
nonisolated struct BranchListRow<Item>: Identifiable {
    enum Content {
        case item(Item, title: String)
        case folder(title: String, symbol: String, isOpen: Bool)
    }

    /// The item's id, or the folder's key in the set of closed folders.
    let id: String
    let depth: Int
    let content: Content

    /// The showing rows of `nodes`; a closed folder hides everything below it. O(showing rows).
    static func tree(_ nodes: [PathNode<Item>], keyPrefix: String, collapsed: Set<String>,
                     itemID: (Item) -> String) -> [BranchListRow] {
        nodes.flatMap { node -> [BranchListRow] in
            if let item = node.item {
                return [BranchListRow(id: itemID(item), depth: 0, content: .item(item, title: node.name))]
            }
            return group(key: keyPrefix + node.id, title: node.name, symbol: "folder", collapsed: collapsed) {
                tree(node.children ?? [], keyPrefix: keyPrefix, collapsed: collapsed, itemID: itemID)
            }
        }
    }

    /// A header row and, while it is open, `children` one level further in.
    static func group(key: String, title: String, symbol: String, collapsed: Set<String>,
                      children: () -> [BranchListRow]) -> [BranchListRow] {
        let isOpen = !collapsed.contains(key)
        let header = BranchListRow(id: key, depth: 0, content: .folder(title: title, symbol: symbol, isOpen: isOpen))
        return [header] + (isOpen ? children().map(\.indented) : [])
    }

    private var indented: BranchListRow { BranchListRow(id: id, depth: depth + 1, content: content) }
}
