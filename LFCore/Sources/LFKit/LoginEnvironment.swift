import Foundation

/// The settings of the user's terminal, which an app started from the Dock does not get. Git itself takes only
/// what it depends on (a `PATH` with Homebrew tools, the SSH agent, tokens); hooks, which are the user's own
/// scripts and may need `JAVA_HOME` and the like, take nearly everything.
public enum LoginEnvironment {
    public static let beginMarker = "__LFGIT_ENV_BEGIN__"
    public static let endMarker = "__LFGIT_ENV_END__"

    /// Git commands take only these. Variables such as `GIT_DIR` or `GIT_INDEX_FILE` would point git at the wrong
    /// repository, and everything else is none of git's business.
    private static let allowedNames: Set<String> = [
        "PATH", "SSH_AUTH_SOCK", "SSH_ASKPASS", "SSH_ASKPASS_REQUIRE", "GIT_ASKPASS", "GIT_SSH", "GIT_SSH_COMMAND",
        "GH_TOKEN", "GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN", "GITHUB_ENTERPRISE_TOKEN", "GH_HOST",
        "GITLAB_TOKEN", "GITLAB_ACCESS_TOKEN", "GLAB_TOKEN", "BITBUCKET_TOKEN",
        "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY", "http_proxy", "https_proxy", "all_proxy", "no_proxy",
    ]
    private static let allowedPrefixes = ["GCM_"]
    /// Never given to hooks: they would point git at another repository, or describe the capturing shell.
    private static let hookExcludedNames: Set<String> = [
        "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY",
        "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_NAMESPACE", "PWD", "OLDPWD", "SHLVL", "_",
    ]

    /// The part of a captured environment that every git command runs with.
    public static func forGit(_ captured: [String: String]) -> [String: String] {
        captured.filter { allowedNames.contains($0.key) || allowedPrefixes.contains(where: $0.key.hasPrefix) }
    }

    /// The part of a captured environment that hooks run with.
    public static func forHooks(_ captured: [String: String]) -> [String: String] {
        captured.filter { !hookExcludedNames.contains($0.key) }
    }

    /// Asks the user's login shell for its whole environment (with a time limit: a slow `.zshrc` must not stall the app).
    /// Returns nothing when the shell cannot be run, times out or prints nothing recognizable.
    public static func capture(shell: String? = nil, timeout: TimeInterval = 8) -> [String: String] {
        let shell = shell ?? ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("lfgit-env-\(UUID().uuidString).out")
        guard FileManager.default.createFile(atPath: output.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let handle = try? FileHandle(forWritingTo: output) else { return [:] }
        defer {
            try? handle.close()
            try? FileManager.default.removeItem(at: output)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        // -l reads the login files and -i the interactive ones (.zshrc), where most people export PATH and tokens.
        process.arguments = ["-l", "-i", "-c", "printf '%s' '\(beginMarker)'; /usr/bin/env -0; printf '%s' '\(endMarker)'"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return [:] }
        let pid = process.processIdentifier
        let timer = Watchdog(after: timeout) { if process.isRunning { kill(pid, SIGKILL) } }
        process.waitUntilExit()
        timer.cancel()
        guard process.terminationReason == .exit, let data = try? Data(contentsOf: output) else { return [:] }
        return parse(data)
    }

    private static func parse(_ data: Data) -> [String: String] {
        let text = String(decoding: data, as: UTF8.self)
        guard let begin = text.range(of: beginMarker), let end = text.range(of: endMarker, range: begin.upperBound..<text.endIndex) else {
            return [:]
        }
        var result: [String: String] = [:]
        for entry in text[begin.upperBound..<end.lowerBound].split(separator: "\0") {
            guard let equals = entry.firstIndex(of: "=") else { continue }
            result[String(entry[..<equals])] = String(entry[entry.index(after: equals)...])
        }
        return result
    }
}

/// The captured terminal settings that git commands and hooks run with.
public final class GitEnvironment: @unchecked Sendable {
    public static let shared = GitEnvironment()

    private let lock = NSLock()
    private var gitValues: [String: String] = [:]
    private var hookValues: [String: String] = [:]

    /// What every git command runs with.
    public var current: [String: String] {
        lock.withLock { gitValues }
    }

    /// What commands that run hooks get on top.
    public var hooks: [String: String] {
        lock.withLock { hookValues }
    }

    /// Takes a whole captured environment and keeps from it what git and hooks each may see.
    public func set(_ captured: [String: String]) {
        let git = LoginEnvironment.forGit(captured)
        let hooks = LoginEnvironment.forHooks(captured)
        lock.withLock {
            gitValues = git
            hookValues = hooks
        }
    }
}

extension GitEnvironment {
    /// Which `git` the app runs and its version, for the settings screen.
    public func gitLocation() -> (path: String, version: String)? {
        let which = Process()
        which.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        which.arguments = ["git"]
        which.environment = ProcessInfo.processInfo.environment.merging(current) { _, new in new }
        let pipe = Pipe()
        which.standardOutput = pipe
        which.standardError = FileHandle.nullDevice
        guard (try? which.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        which.waitUntilExit()
        let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty,
              let version = try? Git(directory: FileManager.default.temporaryDirectory).run(["--version"]).text else { return nil }
        return (path, version)
    }
}
