/// Which rows the three-pane view has, worked out from the conflicts alone (never per line), so a row of
/// a multi-million-line file is found in O(log conflicts).
nonisolated struct ThreePaneLayout: Sendable {
    /// Where a line's text comes from.
    enum Source: Equatable, Sendable {
        case file(line: Int)
        case custom(conflict: Int, offset: Int)
    }

    /// A piece of one conflict's result.
    enum Part: Sendable {
        case lines(Range<Int>) // file lines
        case custom(count: Int)

        var count: Int {
            switch self {
            case .lines(let range): range.count
            case .custom(let count): count
            }
        }
    }

    struct Cell: Equatable, Sendable {
        /// Line number within the pane's own version of the file.
        let number: Int
        let source: Source
    }

    struct Row: Sendable {
        var conflict: Int?
        var isHeader = false
        var current: Cell?
        var result: Cell?
        var incoming: Cell?

        func cell(_ pane: MergePane) -> Cell? {
            switch pane {
            case .current: current
            case .result: result
            case .incoming: incoming
            }
        }
    }

    private struct Block {
        let span: ConflictSpan
        let current: Range<Int>
        let incoming: Range<Int>
        let result: [Part]
        let resultCount: Int
        let startRow: Int
        /// Lines each pane has before this conflict.
        let before: (current: Int, result: Int, incoming: Int)

        var height: Int { 1 + max(current.count, resultCount, incoming.count) }
    }

    private let blocks: [Block]
    let rowCount: Int

    init(lineCount: Int, spans: [ConflictSpan], results: [[Part]]) {
        var built: [Block] = []
        var row = 0, nextLine = 1
        var before = (current: 0, result: 0, incoming: 0)
        for (span, result) in zip(spans, results) {
            let shared = span.openLine - nextLine
            row += shared
            before = (before.current + shared, before.result + shared, before.incoming + shared)
            let block = Block(span: span, current: span.currentLines, incoming: span.incomingLines, result: result,
                              resultCount: result.reduce(0) { $0 + $1.count }, startRow: row, before: before)
            built.append(block)
            row += block.height
            before = (before.current + block.current.count, before.result + block.resultCount,
                      before.incoming + block.incoming.count)
            nextLine = span.closeLine + 1
        }
        blocks = built
        rowCount = row + max(0, lineCount - nextLine + 1)
    }

    func headerRow(of conflict: Int) -> Int? {
        blocks.indices.contains(conflict) ? blocks[conflict].startRow : nil
    }

    func row(_ index: Int) -> Row {
        // The last block that starts at or above this row.
        var low = 0, high = blocks.count
        while low < high {
            let middle = (low + high) / 2
            if blocks[middle].startRow <= index { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return shared(line: index + 1, numbers: (index + 1, index + 1, index + 1)) }

        let block = blocks[low - 1]
        let offset = index - block.startRow
        if offset == 0 { return Row(conflict: block.span.index, isHeader: true) }
        if offset < block.height { return body(of: block, at: offset - 1) }

        let below = offset - block.height + 1 // 1 for the first line under the conflict
        return shared(line: block.span.closeLine + below,
                      numbers: (block.before.current + block.current.count + below,
                                block.before.result + block.resultCount + below,
                                block.before.incoming + block.incoming.count + below))
    }

    private func shared(line: Int, numbers: (Int, Int, Int)) -> Row {
        Row(current: Cell(number: numbers.0, source: .file(line: line)),
            result: Cell(number: numbers.1, source: .file(line: line)),
            incoming: Cell(number: numbers.2, source: .file(line: line)))
    }

    private func body(of block: Block, at offset: Int) -> Row {
        func side(_ lines: Range<Int>, before: Int) -> Cell? {
            offset < lines.count ? Cell(number: before + offset + 1, source: .file(line: lines.lowerBound + offset)) : nil
        }
        return Row(conflict: block.span.index,
                   current: side(block.current, before: block.before.current),
                   result: resultSource(of: block, at: offset).map { Cell(number: block.before.result + offset + 1, source: $0) },
                   incoming: side(block.incoming, before: block.before.incoming))
    }

    private func resultSource(of block: Block, at offset: Int) -> Source? {
        var rest = offset
        for part in block.result {
            if rest < part.count {
                switch part {
                case .lines(let range): return .file(line: range.lowerBound + rest)
                case .custom: return .custom(conflict: block.span.index, offset: rest)
                }
            }
            rest -= part.count
        }
        return nil
    }
}

extension ConflictSpan {
    nonisolated var currentLines: Range<Int> { (openLine + 1)..<(baseLine > 0 ? baseLine : separatorLine) }
    nonisolated var baseLines: Range<Int> { baseLine > 0 ? (baseLine + 1)..<separatorLine : separatorLine..<separatorLine }
    nonisolated var incomingLines: Range<Int> { (separatorLine + 1)..<closeLine }
}
