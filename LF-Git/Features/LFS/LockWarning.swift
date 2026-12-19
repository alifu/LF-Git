import LFKit

/// Before a commit: which of the staged files somebody else has locked.
nonisolated enum LockWarning {
    static let listedFiles = 8

    static func message(staged: [String], locks: [LFSLock]) -> String? {
        let paths = Set(staged)
        let held = locks.filter { !$0.isMine && paths.contains($0.path) }
        guard !held.isEmpty else { return nil }
        var lines = held.prefix(listedFiles).map { "• \($0.path): locked by \($0.owner)" }
        if held.count > listedFiles { lines.append("… and \(held.count - listedFiles) more") }
        return lines.joined(separator: "\n")
    }

    /// Nil when LFS is not in use. A server that cannot be asked does not block the commit.
    @concurrent
    static func check(_ lfs: GitLFS, staged: [String]) async -> String? {
        guard lfs.isUsed(), let locks = try? lfs.locks() else { return nil }
        return message(staged: staged, locks: locks)
    }
}
