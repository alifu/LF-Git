import Foundation

public struct SSHKey: Sendable, Equatable, Identifiable {
    /// File name of the private key.
    public let name: String
    /// The line to paste into a server's SSH key settings.
    public let publicKey: String

    public var id: String { name }
}

/// Creates and loads SSH keys with the system's own `ssh-keygen` and `ssh-add`.
public struct SSHKeys: Sendable {
    public enum Problem: Error, Equatable, LocalizedError, Sendable {
        case invalidName
        case exists
        case shortPassphrase
        case failed(String)

        public var errorDescription: String? {
            switch self {
            case .invalidName: "Use letters, digits, '.', '_' or '-' for the file name, starting with a letter or digit."
            case .exists: "A file with that name already exists; keys are never overwritten."
            case .shortPassphrase: "A passphrase needs at least 5 characters, or leave it empty."
            case .failed(let reason): reason
            }
        }
    }

    public static let defaultDirectory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")

    public let directory: URL

    public init(directory: URL = SSHKeys.defaultDirectory) {
        self.directory = directory
    }

    public func list() -> [SSHKey] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasSuffix(".pub") }.sorted().compactMap { file in
            guard let text = try? String(contentsOf: directory.appendingPathComponent(file), encoding: .utf8) else { return nil }
            return SSHKey(name: String(file.dropLast(4)), publicKey: text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Makes an ed25519 key pair.
    @discardableResult
    public func generate(name: String, comment: String, passphrase: String) throws -> SSHKey {
        guard name.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9._-]*/#) != nil, !name.hasSuffix(".pub") else { throw Problem.invalidName }
        guard passphrase.isEmpty || passphrase.count >= 5 else { throw Problem.shortPassphrase }
        let file = directory.appendingPathComponent(name)
        let files = FileManager.default
        guard !files.fileExists(atPath: file.path), !files.fileExists(atPath: file.path + ".pub") else { throw Problem.exists }
        try files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var arguments = ["-q", "-t", "ed25519", "-C", comment, "-f", file.path]
        // Only the empty passphrase goes on the command line, where every user of the Mac could see it. A real one
        // goes through the environment, which only this user's processes can read.
        if passphrase.isEmpty { arguments += ["-N", ""] }
        try Self.run("/usr/bin/ssh-keygen", arguments, passphrase: passphrase)
        guard let key = list().first(where: { $0.name == name }) else { throw Problem.failed("ssh-keygen made no key.") }
        return key
    }

    /// Loads the key into the running ssh-agent.
    /// - Parameter storeInKeychain: also keep the passphrase in the macOS keychain.
    public func addToAgent(_ name: String, passphrase: String, storeInKeychain: Bool = true,
                           agentSocket: String? = nil) throws {
        guard list().contains(where: { $0.name == name }) else { throw Problem.invalidName }
        let arguments = (storeInKeychain ? ["--apple-use-keychain"] : []) + [directory.appendingPathComponent(name).path]
        try Self.run("/usr/bin/ssh-add", arguments, passphrase: passphrase,
                     extra: agentSocket.map { ["SSH_AUTH_SOCK": $0] } ?? [:])
    }

    /// The passphrase reaches the tool through `SSH_ASKPASS`, as an environment variable of that one process.
    private static func run(_ tool: String, _ arguments: [String], passphrase: String, extra: [String: String] = [:]) throws {
        let files = FileManager.default
        let askpass = files.temporaryDirectory.appendingPathComponent("lfgit-askpass-\(UUID().uuidString)")
        let script = "#!/bin/sh\nprintf '%s\\n' \"$LFGIT_PASSPHRASE\"\n"
        guard files.createFile(atPath: askpass.path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o700]) else {
            throw Problem.failed("cannot create a temporary file for the passphrase prompt")
        }
        defer { try? files.removeItem(at: askpass) }

        let process = Process()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.environment = Git.inheritedEnvironment.merging(extra) { _, new in new }.merging([
            "SSH_ASKPASS": askpass.path, "SSH_ASKPASS_REQUIRE": "force", "LFGIT_PASSPHRASE": passphrase,
        ]) { _, new in new }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        // A wrong passphrase makes ssh-add ask again for ever.
        let watchdog = Watchdog(after: 30) { process.terminate() }
        defer { withExtendedLifetime(watchdog) {} }
        try process.run()
        let message = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let text = String(decoding: message, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Problem.failed(text.isEmpty ? "\(process.arguments?.last ?? tool): the passphrase was not accepted." : text)
        }
    }
}
