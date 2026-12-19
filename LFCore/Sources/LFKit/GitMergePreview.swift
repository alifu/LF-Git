import Foundation

/// What a merge or a rebase would conflict on, found without touching the work tree, the index or any branch.
public struct MergePreview: Sendable, Equatable {
    public struct File: Sendable, Equatable, Identifiable {
        public enum Kind: Sendable, Equatable { case text, binary }

        public let path: String
        public let kind: Kind
        /// Marked conflicts in the file; zero for binary files and for conflicts such as modify/delete.
        public let conflictCount: Int

        public var id: String { path }

        public init(path: String, kind: Kind, conflictCount: Int) {
            self.path = path
            self.kind = kind
            self.conflictCount = conflictCount
        }
    }

    public let files: [File]
    /// For a rebase: "1a2b3c4 subject" of the commit it would stop at. Later commits are not checked, because
    /// what they conflict on depends on how that one is resolved.
    public let stoppedAt: String?

    public var isClean: Bool { files.isEmpty }

    public init(files: [File], stoppedAt: String? = nil) {
        self.files = files
        self.stoppedAt = stoppedAt
    }
}

extension GitClient {
    /// Longest rebase that is previewed: each commit costs two git processes.
    public static let previewCommitLimit = 100

    /// The conflicts of merging `revision` into HEAD. Needs git 2.38 or later.
    public func previewMerge(of revision: String) throws -> MergePreview {
        try requireName(revision, what: "revision")
        return MergePreview(files: try inspect(try mergeTree(["HEAD", revision])))
    }

    /// The first conflict of rebasing HEAD onto `revision`. Needs git 2.40 or later.
    public func previewRebase(onto revision: String) throws -> MergePreview {
        try requireName(revision, what: "revision")
        var base = try git.run(["rev-parse", "--verify", "\(revision)^{commit}"]).text
        // The commits a rebase would replay: no merges, and none whose change is already on the other side.
        let commits = try git.run(["rev-list", "--reverse", "--topo-order", "--no-merges", "--cherry-pick",
                                   "--right-only", "\(base)...HEAD"]).text.split(separator: "\n").map(String.init)
        guard commits.count <= Self.previewCommitLimit else {
            throw GitClientError.unsupported("The rebase replays \(commits.count) commits; the dry run stops at \(Self.previewCommitLimit).")
        }
        for commit in commits {
            let result = try mergeTree(["--merge-base=\(commit)^", base, commit])
            guard result.paths.isEmpty else {
                let stoppedAt = try git.run(["log", "-1", "--no-show-signature", "--format=%h %s", commit, "--"]).text
                return MergePreview(files: try inspect(result), stoppedAt: stoppedAt)
            }
            // An unreferenced commit, so the next one has something to apply to; git collects it later.
            base = try git.run(["commit-tree", result.tree, "-p", base, "-m", "preview"],
                               environment: Self.previewIdentity).text
        }
        return MergePreview(files: [])
    }

    private static let previewIdentity = [
        "GIT_AUTHOR_NAME": "LF-Git", "GIT_AUTHOR_EMAIL": "preview@localhost",
        "GIT_COMMITTER_NAME": "LF-Git", "GIT_COMMITTER_EMAIL": "preview@localhost",
    ]

    /// The merged tree and the conflicted paths.
    private func mergeTree(_ arguments: [String]) throws -> (tree: String, paths: [String]) {
        let full = ["merge-tree", "--write-tree", "-z", "--name-only", "--no-messages"] + arguments
        let result = try git.run(full, allowedStatuses: [0, 1])
        let fields = result.stdout.split(separator: 0, omittingEmptySubsequences: true)
            .map { String(decoding: $0, as: UTF8.self) }
        // Status 1 is also what some failures exit with; only a printed tree means the merge ran.
        guard let tree = fields.first else {
            throw GitError.failed(arguments: full, status: result.status, stderr: result.stderr)
        }
        return (tree, Array(fields.dropFirst()))
    }

    /// Reads each conflicted file out of the merged tree and counts its conflicts with the engine.
    private func inspect(_ merged: (tree: String, paths: [String])) throws -> [MergePreview.File] {
        guard !merged.paths.isEmpty else { return [] }
        let root = try git.repositoryRoot()
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("lfgit-preview-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }
        return try merged.paths.map { path in
            let blob = try git.run(["cat-file", "blob", "\(merged.tree):\(path)"], outputFile: scratch,
                                   allowedStatuses: [0, 128])
            // Not in the merged tree (renamed or removed on the way): a conflict with nothing to count.
            guard blob.status == 0 else { return MergePreview.File(path: path, kind: .text, conflictCount: 0) }
            if try LFFileProbe(path: scratch.path).kind == .binary {
                return MergePreview.File(path: path, kind: .binary, conflictCount: 0)
            }
            let markerSize = git.markerSize(forPath: root.appendingPathComponent(path).path)
            let count = try LFDocument(path: scratch.path, markerSize: markerSize).info.conflictCount
            return MergePreview.File(path: path, kind: .text, conflictCount: count)
        }
    }
}
