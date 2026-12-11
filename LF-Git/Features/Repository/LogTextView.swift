import AppKit
import SwiftUI

/// What has to change in a log view to show new text.
nonisolated enum LogTextUpdate: Equatable {
    case none
    case append(String)
    case replace(String)

    /// Text from one `source` only ever grows, so when it is longer only the new end is needed: O(new text),
    /// however long the log already is.
    static func from(shownBytes: Int, shownSource: String?, to text: String, source: String) -> LogTextUpdate {
        let bytes = text.utf8.count
        guard source == shownSource, bytes >= shownBytes else { return .replace(text) }
        guard bytes > shownBytes else { return .none }
        return .append(String(decoding: text.utf8.dropFirst(shownBytes), as: UTF8.self))
    }
}

/// Read-only, selectable, monospaced text for logs of any length.
///
/// An AppKit text view because a SwiftUI `Text` lays out the whole string: hundreds of thousands of characters froze
/// the window and could be left blank after switching apps. This one lays out only what is on screen
/// (O(visible lines)) and, with `followsEnd`, stays at the end while the user is there.
struct LogTextView: NSViewRepresentable {
    let text: String
    /// Names what `text` is. While it stays the same, `text` may only grow.
    var source = ""
    var isSubdued = false
    /// On for output that is still arriving; off for a message to be read from the top.
    var followsEnd = true
    var identifier = "log-text"

    final class Coordinator {
        var shownBytes = 0
        var shownSource: String?
    }

    /// How close to the end still counts as being at the end.
    private static let endTolerance: CGFloat = 20

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isEditable = false
        view.isRichText = false
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 7, height: 10)
        view.layoutManager?.allowsNonContiguousLayout = true
        view.setAccessibilityIdentifier(identifier)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, let storage = view.textStorage else { return }
        let shown = context.coordinator
        let wasAtEnd = scroll.contentView.bounds.maxY >= view.frame.height - Self.endTolerance
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular),
            .foregroundColor: NSColor.theme(isSubdued ? .textSubtle : .text),
        ]
        let update = LogTextUpdate.from(shownBytes: shown.shownBytes, shownSource: shown.shownSource, to: text, source: source)
        switch update {
        case .none:
            return
        case .append(let end):
            storage.append(NSAttributedString(string: end, attributes: attributes))
        case .replace(let all):
            storage.setAttributedString(NSAttributedString(string: all, attributes: attributes))
        }
        let isNewSource = shown.shownSource != source
        shown.shownBytes = text.utf8.count
        shown.shownSource = source
        if followsEnd, wasAtEnd || isNewSource { view.scrollToEndOfDocument(nil) }
    }
}
