import Testing
@testable import LF_Git

@MainActor
@Suite("Branch list rows")
struct BranchListRowTests {
    private let nodes = PathNode.build(["feature/ui/login", "feature/ui/logout", "feature/api", "main"], path: { $0 })

    private func rows(collapsed: Set<String> = []) -> [BranchListRow<String>] {
        BranchListRow.tree(nodes, keyPrefix: "local:", collapsed: collapsed, itemID: { "id:" + $0 })
    }

    @Test("open folders list everything below them, one level deeper each time")
    func open() {
        #expect(rows().map(\.id) == ["local:feature/", "local:feature/ui/", "id:feature/ui/login", "id:feature/ui/logout",
                                     "id:feature/api", "id:main"])
        #expect(rows().map(\.depth) == [0, 1, 2, 2, 1, 0])
    }

    @Test("a closed folder hides everything below it")
    func closed() {
        #expect(rows(collapsed: ["local:feature/"]).map(\.id) == ["local:feature/", "id:main"])
    }

    @Test("a group puts its rows one level down, and none when closed")
    func group() {
        let open = BranchListRow.group(key: "remote:origin", title: "origin", symbol: "cloud", collapsed: []) { rows() }
        let shut = BranchListRow.group(key: "remote:origin", title: "origin", symbol: "cloud", collapsed: ["remote:origin"]) { rows() }

        #expect(open.map(\.depth) == [0] + rows().map { $0.depth + 1 })
        #expect(shut.map(\.id) == ["remote:origin"])
    }
}
