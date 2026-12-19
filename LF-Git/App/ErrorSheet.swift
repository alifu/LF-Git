import AppKit
import SwiftUI

/// What the error dialog shows of a message that may be megabytes long.
nonisolated enum ErrorText {
    static let headLimit = 50_000
    /// The end gets the larger share: that is usually where a command says what failed.
    static let tailLimit = 150_000

    /// The text itself, or its start and end when it is longer than both limits together. O(n), once.
    static func shortened(_ text: String) -> String {
        let limit = headLimit + tailLimit
        // The byte count is cheap and never smaller than the character count.
        guard text.utf8.count > limit else { return text }
        let count = text.count
        guard count > limit else { return text }
        return String(localized: "\(text.prefix(headLimit))\n\n… \(String(count - limit)) characters left out (Copy gives everything) …\n\n\(text.suffix(tailLimit))")
    }
}

/// "Something went wrong", a third of the screen high with the message scrolling inside. A sheet rather than an
/// alert: an alert cannot be sized, and it froze the app laying out a long log.
struct ErrorSheet: View {
    let message: String
    /// Changes with every new message, so the text view starts over.
    let number: Int
    @Environment(\.dismiss) private var dismiss

    private static let width: CGFloat = 640
    private static let minHeight: CGFloat = 240

    private var height: CGFloat {
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        return max((screen?.visibleFrame.height ?? 0) / 3, Self.minHeight)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("Something went wrong", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .padding(12)
            Divider()
            LogTextView(text: ErrorText.shortened(message), source: "error-\(number)", followsEnd: false,
                        identifier: "error-text")
            Divider()
            HStack {
                Button("Copy") { Clipboard.copy(message) }
                    .accessibilityIdentifier("error-copy")
                Spacer()
                Button("OK") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("error-ok")
            }
            .padding(12)
        }
        .frame(width: Self.width, height: height)
        .background(.theme(.background))
        .onExitCommand { dismiss() }
    }
}

#if DEBUG
#Preview("Error") {
    ErrorSheet(message: String(localized: "git push failed (exit 1):\nremote rejected the branch"), number: 1)
}
#endif
