import AppKit
import LFKit
import SwiftUI

/// The JetBrains-style surface: Current | Result | Incoming in one table, so the panes scroll together and
/// rows stay built on demand. The result is changed with the accept links or the Edit box.
struct ThreePaneTableView: NSViewRepresentable {
    let editor: EditorModel
    var onCompare: (Int) -> Void
    var onEdit: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(editor: editor)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let table = ThreePaneNSTableView()
        table.rowHeight = EditorMetrics.rowHeight
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .regular
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = false
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClicked)
        table.backgroundColor = .theme(.background)
        table.style = .plain
        table.gridStyleMask = .solidVerticalGridLineMask
        table.columnAutoresizingStyle = .noColumnAutoresizing // tile() keeps the three equal
        table.setAccessibilityIdentifier("conflict-editor")
        for pane in MergePane.allCases {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("pane-\(pane.rawValue)"))
            column.title = pane.title
            column.minWidth = 0
            table.addTableColumn(column)
        }
        table.dataSource = context.coordinator
        table.delegate = context.coordinator

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.backgroundColor = .theme(.background)
        context.coordinator.table = table
        table.onCopy = { [weak coordinator = context.coordinator] rows in coordinator?.text(ofRows: rows) ?? "" }
        table.onHorizontalScroll = { [weak coordinator = context.coordinator] delta in coordinator?.scrollCode(by: delta) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        // Reading these registers the observation; SwiftUI calls us again when they change.
        let revision = editor.revision
        let focus = editor.focusedConflict
        let scrollRequest = editor.scrollRequest
        context.coordinator.onCompare = onCompare
        context.coordinator.onEdit = onEdit
        context.coordinator.show(editor)
        context.coordinator.update(revision: revision, focus: focus, scrollRequest: scrollRequest)
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        private(set) var editor: EditorModel
        weak var table: NSTableView?
        var onCompare: (Int) -> Void = { _ in }
        var onEdit: (Int) -> Void = { _ in }
        private var layout: ThreePaneLayout
        private var shownRevision = -1
        private var shownFocus: Int?
        private var shownScrollRequest = -1
        private var gutterWidth: CGFloat
        private var codeOffset: CGFloat = 0
        /// The pane ⌘C copies: the one last clicked.
        private var copyPane = MergePane.result

        init(editor: EditorModel) {
            self.editor = editor
            layout = editor.threePaneLayout()
            gutterWidth = Self.gutterWidth(for: editor)
            super.init()
        }

        private static func gutterWidth(for editor: EditorModel) -> CGFloat {
            let digits = String(repeating: "8", count: max(3, String(editor.lineCount).count))
            return ceil((digits as NSString).size(withAttributes: [.font: EditorMetrics.gutterFont]).width) + 6
        }

        func show(_ newEditor: EditorModel) {
            guard newEditor !== editor else { return }
            editor = newEditor
            gutterWidth = Self.gutterWidth(for: newEditor)
            codeOffset = 0
            shownRevision = -1
            shownFocus = nil
            shownScrollRequest = -1
        }

        func update(revision: Int, focus: Int?, scrollRequest: Int) {
            guard let table else { return }
            if revision != shownRevision {
                shownRevision = revision
                shownFocus = focus
                layout = editor.threePaneLayout()
                table.reloadData() // a resolution can add or remove rows
            } else if focus != shownFocus {
                shownFocus = focus
                table.enumerateAvailableRowViews { rowView, row in
                    guard let rowView = rowView as? ThreePaneRowView else { return }
                    configure(rowView, row: row)
                    rowView.needsDisplay = true
                }
            }
            if scrollRequest != shownScrollRequest {
                shownScrollRequest = scrollRequest
                if let focus, let row = layout.headerRow(of: focus) { scroll(table, toRow: row) }
            }
        }

        private func scroll(_ table: NSTableView, toRow row: Int) {
            guard let clip = table.enclosingScrollView?.contentView else { return }
            var target = clip.bounds
            target.origin.y = table.rect(ofRow: row).minY - EditorMetrics.rowHeight * 4
            clip.setBoundsOrigin(clip.constrainBoundsRect(target).origin)
            table.enclosingScrollView?.reflectScrolledClipView(clip)
        }

        /// Shifts the code of all three panes together.
        func scrollCode(by delta: CGFloat) {
            let offset = min(max(codeOffset + delta, 0), EditorMetrics.contentWidth)
            guard offset != codeOffset else { return }
            codeOffset = offset
            table?.enumerateAvailableRowViews { rowView, _ in
                for column in 0..<rowView.numberOfColumns {
                    (rowView.view(atColumn: column) as? PaneLineCell)?.scroll(to: offset)
                }
            }
        }

        // MARK: Data source

        func numberOfRows(in tableView: NSTableView) -> Int {
            layout.rowCount
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let rowView = ThreePaneRowView()
            configure(rowView, row: row)
            return rowView
        }

        private func configure(_ rowView: ThreePaneRowView, row: Int) {
            let value = layout.row(row)
            rowView.backgrounds = MergePane.allCases.map { background(for: value, pane: $0) }
            rowView.focused = value.conflict != nil && value.conflict == editor.focusedConflict
        }

        private func background(for row: ThreePaneLayout.Row, pane: MergePane) -> LFThemeToken? {
            guard let conflict = row.conflict else { return nil }
            switch pane {
            case .current: return row.isHeader ? .conflictCurrentHeader : .conflictCurrentBody
            case .incoming: return row.isHeader ? .conflictIncomingHeader : .conflictIncomingBody
            case .result:
                if row.isHeader || editor.choice(of: conflict) == .unresolved { return row.isHeader ? .conflictBaseHeader : .conflictBaseBody }
                return nil
            }
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn, let index = tableView.tableColumns.firstIndex(of: tableColumn),
                  let pane = MergePane(rawValue: index) else { return nil }
            let value = layout.row(row)
            if value.isHeader, let conflict = value.conflict {
                let cell = tableView.makeView(withIdentifier: PaneHeaderCell.identifier, owner: nil) as? PaneHeaderCell
                    ?? PaneHeaderCell(frame: .zero)
                let labels = editor.labels(of: conflict)
                cell.configure(pane: pane, conflict: conflict, choice: editor.choice(of: conflict),
                               label: pane == .current ? labels.current : labels.incoming, hasBase: editor.hasBase(conflict))
                cell.onAction = { [weak self] conflict, action in self?.perform(action, on: conflict) }
                return cell
            }
            let cell = tableView.makeView(withIdentifier: PaneLineCell.identifier, owner: nil) as? PaneLineCell
                ?? PaneLineCell(frame: .zero)
            let line = value.cell(pane)
            let name = switch pane {
            case .current: String(localized: "Current")
            case .result: String(localized: "Result")
            case .incoming: String(localized: "Incoming")
            }
            cell.configure(number: line?.number, gutter: gutterWidth, text: text(of: line, in: value, pane: pane),
                           offset: codeOffset, pane: name)
            return cell
        }

        private func text(of line: ThreePaneLayout.Cell?, in row: ThreePaneLayout.Row, pane: MergePane) -> NSAttributedString {
            guard let line else { return NSAttributedString() }
            let attributed = RowStyle.highlighted(editor.text(of: line.source), language: editor.language)
            if let conflict = row.conflict, pane != .result {
                let choice = editor.choice(of: conflict)
                if choice != .unresolved && !choice.includes(pane) { RowStyle.dim(attributed) }
            }
            return attributed
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let table, table.selectedRow >= 0 else { return }
            if let pane = MergePane(rawValue: table.clickedColumn) { copyPane = pane }
            if let conflict = layout.row(table.selectedRow).conflict {
                editor.focusedConflict = conflict
            }
        }

        @objc func doubleClicked() {
            guard let table, table.clickedRow >= 0, let conflict = layout.row(table.clickedRow).conflict else { return }
            editor.focusedConflict = conflict
            onEdit(conflict)
        }

        /// The selected lines of the last clicked pane.
        func text(ofRows rows: IndexSet) -> String {
            rows.compactMap { layout.row($0).cell(copyPane).map { editor.text(of: $0.source) } }
                .joined(separator: "\n")
        }

        private func perform(_ action: PaneHeaderCell.Action, on conflict: Int) {
            editor.focusedConflict = conflict
            let choice = editor.choice(of: conflict)
            switch action {
            case .takeCurrent: editor.resolve(conflict, as: choice.taking(.current))
            case .takeIncoming: editor.resolve(conflict, as: choice.taking(.incoming))
            case .base: editor.resolve(conflict, as: .base)
            case .undo: editor.resolve(conflict, as: .unresolved)
            case .edit: onEdit(conflict)
            case .compare: onCompare(conflict)
            }
        }
    }
}

/// Copies like the inline table, and hands sideways scrolling to the panes.
final class ThreePaneNSTableView: NSTableView {
    var onCopy: ((IndexSet) -> String)?
    var onHorizontalScroll: ((CGFloat) -> Void)?

    /// Splits the visible width into equal panes, at first show and on every resize.
    override func tile() {
        if let visible = enclosingScrollView?.contentSize.width, !tableColumns.isEmpty {
            let width = floor(visible / CGFloat(tableColumns.count))
            for column in tableColumns where column.width != width {
                column.width = width
            }
        }
        super.tile()
    }

    override func resize(withOldSuperviewSize oldSize: NSSize) {
        super.resize(withOldSuperviewSize: oldSize)
        tile()
    }

    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) {
            onHorizontalScroll?(-event.scrollingDeltaX)
        } else {
            super.scrollWheel(with: event)
        }
    }

    @objc func copy(_ sender: Any?) {
        guard let onCopy, !selectedRowIndexes.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(onCopy(selectedRowIndexes), forType: .string)
    }
}
