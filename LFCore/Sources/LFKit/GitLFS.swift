import Foundation

public struct LFSFile: Sendable, Equatable, Identifiable {
    public let path: String
    public let size: Int
    /// False while the work tree holds only the pointer file.
    public let isDownloaded: Bool

    public var id: String { path }

    public init(path: String, size: Int, isDownloaded: Bool) {
        self.path = path
        self.size = size
        self.isDownloaded = isDownloaded
    }
}

public struct LFSLock: Sendable, Equatable, Identifiable {
    public let id: String
    /// Only ever compared with local paths and passed back to `git lfs`; see `GitLFS.isSafe`.
    public let path: String
    public let owner: String
    public let isMine: Bool

    public init(id: String, path: String, owner: String, isMine: Bool) {
        self.id = id
        self.path = path
        self.owner = owner
        self.isMine = isMine
    }
}

/// Git LFS through the user's own `git lfs`. Every call fails harmlessly when it is not installed.
public struct GitLFS: Sendable {
    private let git: Git
    private let environment: [String: String]
    private static let lockTimeout: TimeInterval = 20

    public init(directory: URL, environment: [String: String] = [:], log: GitCommandLog? = nil) {
        git = Git(directory: directory, log: log)
        self.environment = environment
    }

    public func isInstalled() -> Bool {
        (try? run(["lfs", "version"])) != nil
    }

    /// True when this repository asks LFS to manage some files.
    public func isUsed() -> Bool {
        // At any depth, committed or not: the pathspec must be read as a pattern here.
        (try? git.run(["grep", "-q", "--untracked", "filter=lfs", "--", "*.gitattributes"], environment: environment,
                      allowedStatuses: [0, 1], literalPathspecs: false).status) == 0
    }

    public func files() throws -> [LFSFile] {
        let object = try json(try run(["lfs", "ls-files", "--json"]))
        let files = (object as? [String: Any])?["files"] as? [[String: Any]] ?? []
        return files.compactMap { file in
            guard let name = file["name"] as? String, Self.isSafe(name) else { return nil }
            return LFSFile(path: name, size: file["size"] as? Int ?? 0, isDownloaded: file["checkout"] as? Bool ?? false)
        }
    }

    /// Adds a pattern such as `*.psd` to `.gitattributes`.
    public func track(_ pattern: String) throws {
        guard !pattern.isEmpty, !pattern.hasPrefix("-"), !pattern.contains(where: { $0.isNewline || $0 == "\0" }) else {
            throw GitClientError.unsupported("Enter a file pattern on one line, such as *.psd.")
        }
        try run(["lfs", "track", "--", pattern])
    }

    /// The server's locks, split into ours and theirs by the server itself (names are not compared).
    public func locks() throws -> [LFSLock] {
        guard let object = try json(try run(["lfs", "locks", "--verify", "--json"], timeout: Self.lockTimeout)) as? [String: Any]
        else { throw GitError.unexpectedOutput("git lfs locks") }
        func parse(_ key: String, mine: Bool) -> [LFSLock] {
            (object[key] as? [[String: Any]] ?? []).compactMap { lock in
                guard let path = lock["path"] as? String, Self.isSafe(path), let id = lock["id"] as? String else { return nil }
                let owner = (lock["owner"] as? [String: Any])?["name"] as? String ?? ""
                return LFSLock(id: id, path: path, owner: ServerText.clean(owner), isMine: mine)
            }
        }
        return parse("ours", mine: true) + parse("theirs", mine: false)
    }

    public func lock(_ path: String) throws {
        try requireSafe(path)
        try run(["lfs", "lock", "--", path], timeout: Self.lockTimeout)
    }

    /// `force` releases somebody else's lock.
    public func unlock(_ path: String, force: Bool = false) throws {
        try requireSafe(path)
        try run(["lfs", "unlock"] + (force ? ["--force"] : []) + ["--", path], timeout: Self.lockTimeout)
    }

    /// A path inside the repository, as far as its text goes: relative, no `..`, no control characters.
    public static func isSafe(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.split(separator: "/").contains("..")
            && ServerText.clean(path) == String(path.prefix(ServerText.limit))
    }

    private func requireSafe(_ path: String) throws {
        guard Self.isSafe(path) else { throw GitClientError.unsupported("'\(path)' is not a path in this repository.") }
    }

    @discardableResult
    private func run(_ arguments: [String], allowed: Set<Int32> = [0], timeout: TimeInterval? = nil) throws -> GitResult {
        try git.run(arguments, environment: environment, allowedStatuses: allowed, timeout: timeout)
    }

    private func json(_ result: GitResult) throws -> Any {
        guard let value = try? JSONSerialization.jsonObject(with: result.stdout) else {
            throw GitError.unexpectedOutput("git lfs")
        }
        return value
    }
}
