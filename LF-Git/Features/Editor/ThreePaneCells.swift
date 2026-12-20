import AppKit
import LFKit

/// Paints each pane's own background behind its cell.
final class ThreePaneRowView: NSTableRowView {
    var backgrounds: [LFThemeToken?] = []
    var focused = false

    override func drawBackground(in dirtyRect: NSRect) {
        for (column, token) in backgrounds.enumerated() where column < numberOfColumns {
            guard let token, let cell = view(atColumn: column) as? NSView else { continue }
            NSColor.theme(token).setFill()
            NSRect(x: cell.frame.minX, y: 0, width: cell.frame.width, height: bounds.height).fill()
        }
        if isSelected {
            NSColor.theme(.lineSelection).withAlphaComponent(0.6).setFill()
            bounds.fill()
        }
        if focused {
            NSColor.theme(.accent).setFill()
            NSRect(x: 0, y: 0, width: EditorMetrics.focusBarWidth, height: bounds.height).fill()
        }
    }

    override func drawSelection(in dirtyRect: NSRect) {}
}

/// Line number + code of one pane. The code is clipped to the pane and shifted by the shared horizontal offset.
final class PaneLineCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("pane-line")

    private let number = NSTextField(labelWithString: "")
    private let code = NSTextField(labelWithString: "")
    private let clip = NSView()
    private var gutterWidth: NSLayoutConstraint!
    private var codeLeading: NSLayoutConstraint!

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = Self.identifier
        number.font = EditorMetrics.gutterFont
        number.alignment = .right
        number.textColor = .theme(.textSubtle)
        code.font = EditorMetrics.codeFont
        code.lineBreakMode = .byClipping
        code.cell?.usesSingleLineMode = true
        code.setContentCompressionResistancePriority(.required, for: .horizontal)
        clip.clipsToBounds = true
        for view in [number, clip, code] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        addSubview(number)
        addSubview(clip)
        clip.addSubview(code)
        gutterWidth = number.widthAnchor.constraint(equalToConstant: 40)
        codeLeading = code.leadingAnchor.constraint(equalTo: clip.leadingAnchor)
        NSLayoutConstraint.activate([
            number.leadingAnchor.constraint(equalTo: leadingAnchor, constant: EditorMetrics.focusBarWidth + 2),
            gutterWidth,
            number.centerYAnchor.constraint(equalTo: centerYAnchor),
            clip.leadingAnchor.constraint(equalTo: number.trailingAnchor, constant: EditorMetrics.gutterPadding),
            clip.trailingAnchor.constraint(equalTo: trailingAnchor),
            clip.topAnchor.constraint(equalTo: topAnchor),
            clip.bottomAnchor.constraint(equalTo: bottomAnchor),
            codeLeading,
            code.centerYAnchor.constraint(equalTo: clip.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(number value: Int?, gutter: CGFloat, text: NSAttributedString, offset: CGFloat, pane: String) {
        code.setAccessibilityLabel("\(pane), \(text.string)")
        gutterWidth.constant = gutter
        number.stringValue = value.map(String.init) ?? ""
        code.attributedStringValue = text
        scroll(to: offset)
    }

    func scroll(to offset: CGFloat) {
        codeLeading.constant = -offset
    }
}

/// The row above a conflict: one per pane. The sides offer "take this", the middle says what the result is.
final class PaneHeaderCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("pane-header")

    enum Action: Int {
        case takeCurrent, takeIncoming, base, edit, compare, undo
    }

    var onAction: ((Int, Action) -> Void)?
    private var conflict = 0
    private let stack = NSStackView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = Self.identifier
        clipsToBounds = true
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: EditorMetrics.focusBarWidth + 8),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(pane: MergePane, conflict: Int, choice: LFChoice, label: String, hasBase: Bool) {
        self.conflict = conflict
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        switch pane {
        case .current, .incoming:
            let isCurrent = pane == .current
            if choice.includes(pane) {
                stack.addArrangedSubview(title(String(localized: "✓ Taken")))
            } else {
                let added = choice.includes(isCurrent ? .incoming : .current)
                let verb = added ? String(localized: "Add") : String(localized: "Accept")
                // The arrows mean nothing when read aloud.
                let spoken = isCurrent ? String(localized: "\(verb) current, conflict \(conflict + 1)")
                    : String(localized: "\(verb) incoming, conflict \(conflict + 1)")
                let button = isCurrent
                    ? link("\(verb) ≫", .takeCurrent, identifier: "accept-current")
                    : link("≪ \(verb)", .takeIncoming, identifier: "accept-incoming")
                button.setAccessibilityLabel(spoken)
                stack.addArrangedSubview(button)
            }
            stack.addArrangedSubview(title(label))
        case .result:
            stack.addArrangedSubview(title(choice == .unresolved ? String(localized: "Unresolved") : choice == .custom ? String(localized: "✓ Edited") : String(localized: "✓ Resolved")))
            if choice != .unresolved { stack.addArrangedSubview(link(String(localized: "Undo"), .undo, identifier: "undo")) }
            if choice == .unresolved && hasBase { stack.addArrangedSubview(link(String(localized: "Accept Base"), .base, identifier: "accept-base")) }
            stack.addArrangedSubview(link(String(localized: "Edit"), .edit, identifier: "edit"))
            stack.addArrangedSubview(link(String(localized: "Compare"), .compare, identifier: "compare"))
        }
    }

    private func title(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = EditorMetrics.headerFont
        label.textColor = .theme(.text)
        label.lineBreakMode = .byTruncatingTail
        // In a narrow pane the title gives way, so the links stay whole.
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    private func link(_ title: String, _ action: Action, identifier: String) -> NSButton {
        let button = NSButton(title: title, target: self, action: #selector(tapped(_:)))
        button.isBordered = false
        button.tag = action.rawValue
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: NSColor.theme(.accentText), .font: NSFont.systemFont(ofSize: 11, weight: .medium),
        ])
        button.setAccessibilityIdentifier("\(identifier)-\(conflict)")
        return button
    }

    @objc private func tapped(_ sender: NSButton) {
        if let action = Action(rawValue: sender.tag) {
            onAction?(conflict, action)
        }
    }
}
