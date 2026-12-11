import Foundation
import LFKit
import Observation

/// Lets git inside the app see what git sees in the user's terminal: the same `PATH`, SSH agent and tokens, and for
/// hooks the rest of the environment too. An app started from the Dock gets none of the exports in `.zshrc`, so
/// token logins and hooks that work in a terminal fail in it.
@Observable
final class TerminalEnvironment {
    static let storageKey = "importTerminalEnvironment"
    static let shared = TerminalEnvironment()

    private(set) var importedNames: [String] = []
    private(set) var gitPath: String?
    private(set) var gitVersion: String?
    private(set) var isLoading = false
    /// The setting is on but the shell gave nothing: it could not be run, or took too long.
    private(set) var didFail = false
    private var loading: Task<Void, Never>?

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.storageKey) as? Bool ?? true
    }

    func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Self.storageKey)
        Task { await reload() }
    }

    /// Reads the login shell again (or forgets it when switched off) and tells git about it.
    func reload() async {
        if let loading { return await loading.value }
        let task = Task { await load() }
        loading = task
        await task.value
        loading = nil
    }

    /// Returns once a read that is under way has finished, so a hook started right after launch has the environment.
    func finishLoading() async {
        await loading?.value
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        let enabled = isEnabled
        let result = await Self.read(enabled: enabled)
        importedNames = result.names
        gitPath = result.path
        gitVersion = result.version
        didFail = enabled && result.didFail
    }

    @concurrent
    nonisolated private static func read(enabled: Bool) async
        -> (names: [String], path: String?, version: String?, didFail: Bool) {
        let captured = enabled ? LoginEnvironment.capture() : [:]
        GitEnvironment.shared.set(captured)
        let location = GitEnvironment.shared.gitLocation()
        return (GitEnvironment.shared.current.keys.sorted(), location?.path, location?.version, captured.isEmpty)
    }
}
