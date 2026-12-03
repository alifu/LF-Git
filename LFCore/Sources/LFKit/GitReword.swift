import Foundation

/// Rewording without a rebase: the commit and everything built on it are recreated with the same file snapshots,
/// so nothing is merged again and nothing can conflict, merges included.
extension GitClient {
    private struct CommitRecord {
        let hash: String
        let tree: String
        let parents: [String]
        let authorName: String
        let authorEmail: String
        let authorDate: String
        let message: Data
    }

    private static let recordFormat = "%H%x00%T%x00%P%x00%an%x00%ae%x00%ad%x00%B"
    private static let recordFieldCount = 7

    /// Changes the message of any commit in the current branch's history. Files and the index are not touched.
    public func rewordCommit(_ commit: GitCommit, message: String) throws {
        guard !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw GitClientError.emptyMessage }
        guard try operation() == nil else {
            throw GitClientError.unsupported("Finish or abort the operation in progress before rewording.")
        }
        let head = try git.run(["rev-parse", "HEAD"]).text
        let ancestry = try git.run(["merge-base", "--is-ancestor", commit.hash, head], allowedStatuses: [0, 1])
        guard ancestry.status == 0 else { throw GitClientError.unsupported("That commit is not on the current branch.") }

        let target = try records(["--no-walk", commit.hash])
        try requireCompleteHistory(of: target)
        let descendants = try records(["--reverse", "--topo-order", "--ancestry-path", "\(commit.hash)..\(head)"])
        let cleaned = try git.run(["stripspace"], stdin: Data(message.utf8)).stdout
        let signing = try signsCommits()

        var replacements: [String: String] = [:]
        for record in target + descendants {
            replacements[record.hash] = try recreate(
                record, parents: record.parents.map { replacements[$0] ?? $0 },
                message: record.hash == commit.hash ? cleaned : record.message, signing: signing
            )
        }
        guard let newHead = replacements[head] else { throw GitClientError.unsupported("That commit is not on the current branch.") }
        // Fails, leaving the branch alone, if HEAD moved while the commits were being recreated.
        try git.run(["update-ref", "-m", "reword: \(commit.hash)", "HEAD", newHead, head])
    }

    private func records(_ selection: [String]) throws -> [CommitRecord] {
        let output = try git.run(["log", "-z", "--no-show-signature", "--encoding=UTF-8", "--date=raw", "--format=\(Self.recordFormat)"] + selection).stdout
        guard !output.isEmpty else { return [] }
        var fields = output.split(separator: 0, omittingEmptySubsequences: false).map { Data($0) }
        if fields.count % Self.recordFieldCount == 1 { fields.removeLast() }
        guard fields.count % Self.recordFieldCount == 0 else {
            throw GitClientError.unsupported("The history could not be read.")
        }
        return try stride(from: 0, to: fields.count, by: Self.recordFieldCount).map { start in
            let text = try fields[start..<start + Self.recordFieldCount - 1].map { field in
                guard let value = String(data: field, encoding: .utf8) else {
                    throw GitClientError.unsupported("An author name in this history is not valid UTF-8; it cannot be rewritten here.")
                }
                return value
            }
            return CommitRecord(hash: text[0], tree: text[1], parents: text[2].split(separator: " ").map(String.init),
                                authorName: text[3], authorEmail: text[4], authorDate: text[5],
                                message: fields[start + Self.recordFieldCount - 1])
        }
    }

    /// At the edge of a shallow clone git hides a commit's parents; recreating it would cut it off from them.
    private func requireCompleteHistory(of records: [CommitRecord]) throws {
        for record in records where record.parents.isEmpty {
            let raw = String(decoding: try git.run(["cat-file", "commit", record.hash]).stdout, as: UTF8.self)
            let headers = raw.components(separatedBy: "\n\n").first ?? raw
            guard !headers.contains("\nparent ") else {
                throw GitClientError.unsupported("This commit is at the edge of a shallow clone; fetch more history first.")
            }
        }
    }

    /// `git commit-tree` ignores `commit.gpgsign`, so the setting is read here.
    private func signsCommits() throws -> Bool {
        try git.run(["config", "--type=bool", "--get", "commit.gpgsign"], allowedStatuses: [0, 1]).text == "true"
    }

    private func recreate(_ record: CommitRecord, parents: [String], message: Data, signing: Bool) throws -> String {
        let arguments = ["-c", "i18n.commitEncoding=UTF-8", "commit-tree", record.tree] + parents.flatMap { ["-p", $0] } + (signing ? ["-S"] : []) + ["-F", "-"]
        return try git.run(arguments, stdin: message, environment: [
            "GIT_AUTHOR_NAME": record.authorName,
            "GIT_AUTHOR_EMAIL": record.authorEmail,
            "GIT_AUTHOR_DATE": "@\(record.authorDate)",
        ]).text
    }
}
