import Foundation
import LFKit

/// How the conflict editor lays out a conflict (Settings › General).
nonisolated enum MergeStyle: String, CaseIterable, Identifiable {
    /// VS Code: one column, both sides stacked between the markers.
    case inline
    /// JetBrains: Current | Result | Incoming.
    case threePane

    static let storageKey = "editor.mergeStyle"

    var id: String { rawValue }

    /// Reads a stored name; anything unknown (or missing) is the inline view.
    init(stored: String?) {
        self = stored.flatMap(MergeStyle.init(rawValue:)) ?? .inline
    }

    var title: String {
        switch self {
        case .inline: String(localized: "VS Code: both sides inline")
        case .threePane: String(localized: "JetBrains: three panes, result in the middle")
        }
    }
}

/// A column of the three-pane view; the raw value is its position.
nonisolated enum MergePane: Int, CaseIterable, Sendable {
    case current, result, incoming

    var title: String {
        switch self {
        case .current: String(localized: "Current")
        case .result: String(localized: "Result")
        case .incoming: String(localized: "Incoming")
        }
    }
}

extension LFChoice {
    /// Whether the side shown in `pane` is already part of this resolution.
    nonisolated func includes(_ pane: MergePane) -> Bool {
        switch self {
        case .bothCurrentFirst, .bothIncomingFirst: pane != .result
        case .current: pane == .current
        case .incoming: pane == .incoming
        default: false
        }
    }

    /// The resolution after taking a side: the second side goes below the first.
    nonisolated func taking(_ pane: MergePane) -> LFChoice {
        switch (self, pane) {
        case (.current, .incoming): .bothCurrentFirst
        case (.incoming, .current): .bothIncomingFirst
        case (_, .current): .current
        case (_, .incoming): .incoming
        case (_, .result): self
        }
    }
}
