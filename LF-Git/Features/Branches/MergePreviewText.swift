import LFKit

/// What the merge and rebase confirmations say about the dry run.
nonisolated enum MergePreviewText {
    static let listedFiles = 8

    static func summary(of preview: MergePreview) -> String {
        guard !preview.isClean else { return "Dry run: no conflicts expected." }
        let count = preview.files.count
        let files = "\(count) file\(count == 1 ? "" : "s")"
        let heading = preview.stoppedAt.map { "Dry run: stops at \($0) with conflicts in \(files); later commits are not checked." }
            ?? "Dry run: \(files) would conflict."
        var lines = [heading] + preview.files.prefix(listedFiles).map { "• \($0.path)\(note($0))" }
        if count > listedFiles { lines.append("… and \(count - listedFiles) more") }
        return lines.joined(separator: "\n")
    }

    /// The preview is only advice: when it cannot run, say why and let the user go on.
    @concurrent
    static func describe(_ preview: @escaping @Sendable () throws -> MergePreview) async -> String {
        do {
            return summary(of: try preview())
        } catch {
            return "Conflicts could not be checked: \(error)"
        }
    }

    private static func note(_ file: MergePreview.File) -> String {
        if file.kind == .binary { return " (binary)" }
        guard file.conflictCount > 0 else { return "" }
        return ": \(file.conflictCount) conflict\(file.conflictCount == 1 ? "" : "s")"
    }
}
