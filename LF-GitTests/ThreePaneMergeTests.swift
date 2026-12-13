import Foundation
import LFKit
import LFTestSupport
import Testing
@testable import LF_Git

@MainActor
@Suite("Three-pane (JetBrains style) conflict view")
struct ThreePaneMergeTests {
    // line 1 "head", conflict 0 (current 2 lines, incoming 1), "mid", conflict 1, "tail"
    private let source = """
    head
    <<<<<<< HEAD
    ours 1
    ours 2
    =======
    theirs 1
    >>>>>>> feature
    mid
    <<<<<<< HEAD
    a
    =======
    b
    >>>>>>> feature
    tail

    """

    private func load(_ source: String, in box: Sandbox) async throws -> EditorModel {
        try await EditorModel.load(path: box.write("a.txt", source), displayPath: "a.txt", repository: nil)
    }

    private func column(_ pane: MergePane, of model: EditorModel) -> [String] {
        let layout = model.threePaneLayout()
        return (0..<layout.rowCount).map { row in
            let value = layout.row(row)
            if value.isHeader { return "#\(value.conflict!)" }
            return value.cell(pane).map { "\($0.number):\(model.text(of: $0.source))" } ?? "-"
        }
    }

    @Test("each pane shows the shared lines and its own side, padded so rows stay aligned")
    func unresolved() async throws {
        let box = Sandbox()
        let model = try await load(source, in: box)

        #expect(column(.current, of: model) == ["1:head", "#0", "2:ours 1", "3:ours 2", "4:mid", "#1", "5:a", "6:tail"])
        #expect(column(.incoming, of: model) == ["1:head", "#0", "2:theirs 1", "-", "3:mid", "#1", "4:b", "5:tail"])
        // No diff3 base: an unresolved conflict adds nothing to the result yet.
        #expect(column(.result, of: model) == ["1:head", "#0", "-", "-", "2:mid", "#1", "-", "3:tail"])
    }

    @Test("accepting both sides grows the result and renumbers the lines below")
    func both() async throws {
        let box = Sandbox()
        let model = try await load(source, in: box)
        model.resolve(0, as: .bothIncomingFirst)

        #expect(column(.result, of: model)
            == ["1:head", "#0", "2:theirs 1", "3:ours 1", "4:ours 2", "5:mid", "#1", "-", "6:tail"])
    }

    @Test("an edited result shows the typed lines, and an empty edit shows none")
    func custom() async throws {
        let box = Sandbox()
        let model = try await load(source, in: box)
        model.edit(0, text: "mine\n")
        model.edit(1, text: "")

        #expect(column(.result, of: model) == ["1:head", "#0", "2:mine", "-", "3:mid", "#1", "-", "4:tail"])
    }

    @Test("an unresolved diff3 conflict starts the result from the common ancestor")
    func base() async throws {
        let box = Sandbox()
        let model = try await load("<<<<<<< HEAD\nours\n||||||| base\nold\n=======\ntheirs\n>>>>>>> x\n", in: box)

        #expect(column(.result, of: model) == ["#0", "1:old"])
    }

    @Test("a file without conflicts has one row per line")
    func noConflicts() async throws {
        let box = Sandbox()
        let model = try await load("one\ntwo\n", in: box)

        #expect(column(.result, of: model) == ["1:one", "2:two"])
    }

    @Test("the header row of each conflict is known, for scrolling and the map")
    func headerRows() async throws {
        let box = Sandbox()
        let layout = try await load(source, in: box).threePaneLayout()

        #expect(layout.headerRow(of: 0) == 1)
        #expect(layout.headerRow(of: 1) == 5)
    }

    @Test("taking the second side appends it after the first", arguments: [
        (LFChoice.unresolved, MergePane.current, LFChoice.current),
        (.unresolved, .incoming, .incoming),
        (.current, .incoming, .bothCurrentFirst),
        (.incoming, .current, .bothIncomingFirst),
        (.custom, .current, .current),
        (.base, .incoming, .incoming),
    ])
    func taking(from choice: LFChoice, pane: MergePane, expected: LFChoice) {
        #expect(choice.taking(pane) == expected)
    }

    @Test("a side already in the result is not offered again")
    func contains() {
        #expect(LFChoice.bothCurrentFirst.includes(.incoming))
        #expect(LFChoice.current.includes(.current))
        #expect(!LFChoice.current.includes(.incoming))
        #expect(!LFChoice.custom.includes(.current))
    }

    @Test("the stored merge style falls back to VS Code")
    func style() {
        #expect(MergeStyle(stored: nil) == .inline)
        #expect(MergeStyle(stored: "gone") == .inline)
        #expect(MergeStyle(stored: MergeStyle.threePane.rawValue) == .threePane)
    }
}
