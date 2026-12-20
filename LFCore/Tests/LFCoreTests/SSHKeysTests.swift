import Foundation
import LFKit
import LFTestSupport
import Testing

@Suite("SSH keys")
struct SSHKeysTests {
    private func keys() -> (Sandbox, SSHKeys) {
        let sandbox = Sandbox()
        return (sandbox, SSHKeys(directory: sandbox.root.appendingPathComponent("ssh")))
    }

    /// True when `passphrase` opens the private key.
    private func opens(_ file: URL, with passphrase: String) throws -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        process.arguments = ["-y", "-P", passphrase, "-f", file.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    @Test("a new key is listed with its public half and is private to the user")
    func generate() throws {
        let (sandbox, keys) = keys()
        defer { withExtendedLifetime(sandbox) {} }

        let key = try keys.generate(name: "id_test", comment: "me@example.com", passphrase: "")

        #expect(key.publicKey.hasPrefix("ssh-ed25519 "))
        #expect(key.publicKey.hasSuffix("me@example.com"))
        #expect(keys.list() == [key])
        let path = keys.directory.appendingPathComponent("id_test").path
        #expect(try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int == 0o600)
    }

    @Test("the passphrase protects the private key")
    func passphrase() throws {
        let (sandbox, keys) = keys()
        defer { withExtendedLifetime(sandbox) {} }

        try keys.generate(name: "locked", comment: "c", passphrase: "open sesame")

        let file = keys.directory.appendingPathComponent("locked")
        #expect(try opens(file, with: "open sesame"))
        #expect(try !opens(file, with: ""))
    }

    @Test("an existing key is never overwritten, and unsafe names are refused")
    func refusals() throws {
        let (sandbox, keys) = keys()
        defer { withExtendedLifetime(sandbox) {} }
        try keys.generate(name: "one", comment: "c", passphrase: "")

        #expect(throws: SSHKeys.Problem.exists) { try keys.generate(name: "one", comment: "c", passphrase: "") }
        for name in ["", "../x", "-f", ".hidden", "a/b", "a.pub"] {
            #expect(throws: SSHKeys.Problem.invalidName) { try keys.generate(name: name, comment: "c", passphrase: "") }
        }
        #expect(throws: SSHKeys.Problem.shortPassphrase) { try keys.generate(name: "two", comment: "c", passphrase: "abc") }
    }
}
